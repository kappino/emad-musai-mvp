import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import httpx

from app import database, deps
from app.main import app


class ArtworkAvailabilityTest(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        deps._login_rate_buckets.clear()
        deps._rate_buckets.clear()
        data_dir = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.enterContext(
            patch.multiple(
                database,
                DATA_DIR=data_dir,
                DB_PATH=data_dir / "musai.db",
                CURATOR_DEMO_EMAIL="curator@example.org",
                CURATOR_DEMO_PASSWORD="demo-password",
                UFFIZI_CURATOR_EMAIL="uffizi@example.org",
                UFFIZI_CURATOR_PASSWORD="uffizi-password",
            )
        )
        await self.enterAsyncContext(app.router.lifespan_context(app))
        self.client = await self.enterAsyncContext(
            httpx.AsyncClient(
                transport=httpx.ASGITransport(app=app),
                base_url="http://test",
            )
        )
        login = await self.client.post(
            "/api/auth/login",
            json={"email": "curator@example.org", "password": "demo-password"},
        )
        self.assertEqual(login.status_code, 200)
        self.assertEqual(login.json()["curator"]["museum_id"], "mann")
        self.curator = {"Authorization": f"Bearer {login.json()['token']}"}

        uffizi_login = await self.client.post(
            "/api/auth/login",
            json={"email": "uffizi@example.org", "password": "uffizi-password"},
        )
        self.assertEqual(uffizi_login.status_code, 200)
        self.assertEqual(uffizi_login.json()["curator"]["museum_id"], "uffizi")
        self.uffizi_curator = {
            "Authorization": f"Bearer {uffizi_login.json()['token']}"
        }

    async def catalog(self, museum_id):
        response = await self.client.get("/api/artworks", params={"museum_id": museum_id})
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.headers["Cache-Control"], "private, no-cache")
        return {art["id"]: art for art in response.json()}

    async def test_creation_and_availability_stay_in_the_selected_museum(self):
        uffizi = await self.catalog("uffizi")
        seed = next(iter(uffizi.values()))
        response = await self.client.post(
            "/api/curator/artworks",
            headers=self.uffizi_curator,
            json={**seed, "code": "UFF-TEST-01"},
        )
        self.assertEqual(response.status_code, 201)
        created = response.json()
        artwork_id = created["id"]
        self.assertEqual(created["museum_id"], "uffizi")
        self.assertNotIn(artwork_id, await self.catalog("mann"))

        path = f"/api/curator/artworks/{artwork_id}/availability"
        loan = {"status": "on_loan", "status_note": "Prestito per una mostra."}
        anonymous = await self.client.patch(path, json=loan)
        self.assertEqual(anonymous.status_code, 401)

        update = await self.client.patch(
            path, json=loan, headers=self.uffizi_curator
        )
        self.assertEqual(update.status_code, 200)
        published = (await self.catalog("uffizi"))[artwork_id]
        self.assertEqual(published["status"], "on_loan")
        self.assertEqual(published["status_note"], loan["status_note"])
        for field in ("museum_id", "title", "room", "floor", "map_x", "map_y", "description"):
            self.assertEqual(published[field], created[field])

        route = await self.client.post("/api/route", json={"artwork_ids": [artwork_id]})
        self.assertEqual(route.status_code, 200)
        self.assertFalse(route.json()["stops"][0]["available"])

        restored = await self.client.patch(
            path,
            json={**loan, "status": "exhibited"},
            headers=self.uffizi_curator,
        )
        self.assertEqual(restored.status_code, 200)
        self.assertEqual(restored.json()["status_note"], "")

    async def test_unmapped_artworks_are_not_route_stops(self):
        seed = next(iter((await self.catalog("mann")).values()))
        created = await self.client.post(
            "/api/curator/artworks",
            headers=self.curator,
            json={**seed, "code": "MANN-UNMAPPED-TEST", "map_x": 0.5, "map_y": 0.5},
        )
        self.assertEqual(created.status_code, 201)
        route = await self.client.post(
            "/api/route",
            json={"artwork_ids": [created.json()["id"]]},
        )
        self.assertEqual(route.status_code, 200)
        stop = route.json()["stops"][0]
        self.assertFalse(stop["available"])
        self.assertEqual(stop["warning"], "Posizione in planimetria da verificare.")

    async def test_mapped_open_data_artwork_is_a_focus_stop(self):
        seed = next(iter((await self.catalog("mann")).values()))
        created = await self.client.post(
            "/api/curator/artworks",
            headers=self.curator,
            json={**seed, "code": "MANN-OPEN-DATA-TEST", "room": "Sala 12 (Open Data)"},
        )
        self.assertEqual(created.status_code, 201)
        route = await self.client.post(
            "/api/route", json={"artwork_ids": [created.json()["id"]]}
        )
        self.assertEqual(route.status_code, 200)
        stop = route.json()["stops"][0]
        self.assertTrue(stop["available"])
        self.assertEqual(stop["step"], 1)
        self.assertEqual(stop["warning"], "")

    async def test_unchanged_catalog_returns_304_until_a_curator_updates_it(self):
        initial = await self.client.get("/api/artworks", params={"museum_id": "mann"})
        self.assertEqual(initial.status_code, 200)
        etag = initial.headers["ETag"]
        artwork_id = initial.json()[0]["id"]

        unchanged = await self.client.get(
            "/api/artworks",
            params={"museum_id": "mann"},
            headers={"If-None-Match": f'"old", W/{etag}'},
        )
        self.assertEqual(unchanged.status_code, 304)
        self.assertEqual(unchanged.content, b"")
        self.assertEqual(unchanged.headers["ETag"], etag)

        uffizi = await self.client.get(
            "/api/artworks",
            params={"museum_id": "uffizi"},
            headers={"If-None-Match": etag},
        )
        self.assertEqual(uffizi.status_code, 200)
        self.assertNotEqual(uffizi.headers["ETag"], etag)

        updated = await self.client.patch(
            f"/api/curator/artworks/{artwork_id}/availability",
            headers=self.curator,
            json={"status": "restoration"},
        )
        self.assertEqual(updated.status_code, 200)
        fresh = await self.client.get(
            "/api/artworks",
            params={"museum_id": "mann"},
            headers={"If-None-Match": etag},
        )
        self.assertEqual(fresh.status_code, 200)
        self.assertNotEqual(fresh.headers["ETag"], etag)
        self.assertEqual(fresh.json()[0]["status"], "restoration")

    async def test_clean_clone_loads_all_173_artworks(self):
        self.assertEqual(len(await self.catalog("mann")), 123)
        self.assertEqual(len(await self.catalog("uffizi")), 50)

    async def test_llm_errors_never_leak_keys_and_overrides_require_curator(self):
        art_id = next(iter((await self.catalog("mann")).keys()))
        # Curatore autenticato con modello fuori allowlist -> 400
        bad_model = await self.client.post(
            f"/api/artworks/{art_id}/ask",
            headers=self.curator,
            json={"question": "Chi è?", "provider": "gemini", "model": "nonexistent-model"},
        )
        self.assertEqual(bad_model.status_code, 400)

        # Se il backend LLM fallisce con un'eccezione contenente una chiave segreta,
        # la risposta 502 non deve mai esporre la chiave
        fake_secret = "FAKE_SECRET_TOKEN_NEVER_LEAK_12345"
        with patch("app.routers.artworks.generate_text", side_effect=RuntimeError(f"boom {fake_secret}")):
            resp = await self.client.post(
                f"/api/artworks/{art_id}/ask",
                json={"question": "Chi è?", "provider": "gemini", "model": "nonexistent-model"},
            )
            self.assertEqual(resp.status_code, 502)
            self.assertNotIn(fake_secret, resp.text)

    async def test_llm_allowlist_is_scoped_per_provider(self):
        art_id = next(iter((await self.catalog("mann")).keys()))
        # Il modello locale NON deve essere accettato quando il provider è gemini
        cross_provider = await self.client.post(
            f"/api/artworks/{art_id}/ask",
            headers=self.curator,
            json={"question": "Chi è?", "provider": "gemini", "model": "qwen3.6-35b-a3b"},
        )
        self.assertEqual(cross_provider.status_code, 400)

    def test_qr_target_url_ignores_spoofed_forwarded_host(self):
        from starlette.requests import Request

        from app import main as app_main

        scope = {
            "type": "http",
            "method": "GET",
            "scheme": "http",
            "path": "/api/qr.svg",
            "server": ("127.0.0.1", 8001),
            "headers": [
                (b"host", b"127.0.0.1:8001"),
                (b"x-forwarded-host", b"evil.example"),
                (b"x-forwarded-proto", b"https"),
            ],
        }
        req = Request(scope)

        with patch.object(app_main, "PUBLIC_BASE_URL", "https://musai.kappino.me"):
            self.assertEqual(
                app_main.build_qr_target_url(req, "mann"),
                "https://musai.kappino.me/app/?museum=mann",
            )

        with patch.object(app_main, "PUBLIC_BASE_URL", ""):
            url = app_main.build_qr_target_url(req, "uffizi")
            self.assertNotIn("evil.example", url)
            self.assertEqual(url, "http://127.0.0.1:8001/app/?museum=uffizi")

    async def test_curator_doubts_returns_ranked_recent_questions(self):
        from app.llm import LlmResult

        art_id = next(iter((await self.catalog("mann")).keys()))
        fake_res = LlmResult(
            text="Risposta sintetica.",
            provider="groq",
            model="openai/gpt-oss-20b",
            latency_ms=42,
        )
        with patch("app.routers.artworks.generate_text", return_value=fake_res):
            for idx in range(12):
                ask = await self.client.post(
                    f"/api/artworks/{art_id}/ask",
                    json={"question": f"Domanda numero {idx + 1}?"},
                )
                self.assertEqual(ask.status_code, 200)

        doubts = await self.client.get(
            "/api/curator/doubts",
            params={"museum_id": "mann"},
            headers=self.curator,
        )
        self.assertEqual(doubts.status_code, 200)
        items = doubts.json()
        self.assertEqual(items[0]["artwork_id"], art_id)
        self.assertEqual(items[0]["questions_count"], 12)
        self.assertEqual(len(items[0]["recent_questions"]), 10)
        self.assertEqual(items[0]["recent_questions"][0]["question"], "Domanda numero 12?")

    async def test_narrate_tour_stop_includes_next_stop_and_floor_change(self):
        from app.llm import LlmResult

        mann = await self.catalog("mann")
        floor0 = next(a for a in mann.values() if a["floor"] == 0)
        floor1 = next(a for a in mann.values() if a["floor"] == 1)
        fake_res = LlmResult(
            text="Racconto evocativo. Bene, la prossima tappa è al Livello 1.",
            provider="groq",
            model="openai/gpt-oss-20b",
            latency_ms=55,
        )
        with patch("app.routers.artworks.generate_text", return_value=fake_res) as mock_gen:
            res = await self.client.post(
                f"/api/artworks/{floor0['id']}/narrate",
                json={
                    "language": "it",
                    "tone": "standard",
                    "next_artwork_id": floor1["id"],
                    "step_index": 1,
                    "total_steps": 2,
                    "tour_title": "Percorso 1 ora",
                },
            )
            self.assertEqual(res.status_code, 200)
            body = res.json()
            self.assertTrue(body["floor_change"])
            self.assertEqual(body["next_artwork_id"], floor1["id"])
            self.assertEqual(body["next_artwork_title"], floor1["title"])
            sys_prompt = mock_gen.call_args.kwargs["system_prompt"]
            self.assertIn(floor1["title"], sys_prompt)
            self.assertIn("scalone", sys_prompt)

    async def test_curator_isolation_blocks_cross_museum_access(self):
        mann_art = next(iter((await self.catalog("mann")).values()))
        uffizi_art = next(iter((await self.catalog("uffizi")).values()))

        # Il curatore MANN non può modificare, creare o leggere dubbi degli Uffizi
        r1 = await self.client.patch(
            f"/api/curator/artworks/{uffizi_art['id']}/availability",
            json={"status": "restoration", "status_note": "test"},
            headers=self.curator,
        )
        self.assertEqual(r1.status_code, 403)

        r2 = await self.client.post(
            "/api/curator/artworks",
            json={**uffizi_art, "code": "UFF-FORBIDDEN-01"},
            headers=self.curator,
        )
        self.assertEqual(r2.status_code, 403)

        r3 = await self.client.get(
            "/api/curator/doubts",
            params={"museum_id": "uffizi"},
            headers=self.curator,
        )
        self.assertEqual(r3.status_code, 403)

        r4 = await self.client.post(
            "/api/tours",
            json={
                "museum_id": "uffizi",
                "title": "Tour vietato",
                "category": "Tema",
                "description": "Test",
                "estimated_minutes": 20,
                "artwork_ids": [uffizi_art["id"]],
            },
            headers=self.curator,
        )
        self.assertEqual(r4.status_code, 403)

        # Viceversa, il curatore Uffizi non può toccare il MANN
        r5 = await self.client.patch(
            f"/api/curator/artworks/{mann_art['id']}/availability",
            json={"status": "on_loan", "status_note": "test"},
            headers=self.uffizi_curator,
        )
        self.assertEqual(r5.status_code, 403)

    async def test_ask_receives_selected_tour_and_history(self):
        ids = list((await self.catalog("mann")).keys())[:3]
        foreign = list((await self.catalog("uffizi")).keys())[0]
        seen = {}

        async def fake(**kwargs):
            seen.update(kwargs)
            raise RuntimeError("stop")

        with patch("app.routers.artworks.generate_text", side_effect=fake):
            await self.client.post(
                f"/api/artworks/{ids[0]}/ask",
                json={
                    "question": "Cosa vedo dopo?",
                    "tour": {"title": "Prova", "stop_ids": ids + [ids[0], foreign]},
                    "history": [{"question": "Chi è?", "answer": "Atlante."}],
                },
            )
        self.assertIn("(3 tappe, ora alla 1)", seen["system_prompt"])
        self.assertIn("PROSSIMA TAPPA: 2.", seen["system_prompt"])
        self.assertIn("Atlante.", seen["user_prompt"])
        self.assertIn("Prova", seen["user_prompt"])

    async def test_knowledge_gap_detection_and_curator_report(self):
        from app.llm import LlmResult

        mann = await self.catalog("mann")
        art_id = next(iter(mann.keys()))
        gap_res = LlmResult(
            text="Non dispongo di dettagli specifici sul peso dell'opera. [LACUNA]",
            provider="groq",
            model="openai/gpt-oss-20b",
            latency_ms=48,
        )
        with patch("app.routers.artworks.generate_text", return_value=gap_res):
            ask = await self.client.post(
                f"/api/artworks/{art_id}/ask",
                json={"question": "Quanto pesa esattamente in chili?", "language": "it", "tone": "kids"},
            )
            self.assertEqual(ask.status_code, 200)
            self.assertNotIn("[LACUNA]", ask.json()["answer"])

        doubts = await self.client.get("/api/curator/doubts", headers=self.curator)
        self.assertEqual(doubts.status_code, 200)
        first = doubts.json()[0]
        self.assertEqual(first["artwork_id"], art_id)
        self.assertEqual(first["gaps_count"], 1)
        self.assertTrue(first["recent_questions"][0]["is_gap"])

        report = await self.client.get("/api/curator/report", headers=self.curator)
        self.assertEqual(report.status_code, 200)
        rep = report.json()
        self.assertEqual(rep["museum_id"], "mann")
        self.assertGreaterEqual(rep["total_questions"], 1)
        self.assertEqual(rep["total_gaps"], 1)
        self.assertGreater(rep["gap_rate_pct"], 0)
        self.assertGreaterEqual(rep["tones_breakdown"].get("kids", 0), 1)
        self.assertEqual(len(rep["top_gaps"]), 1)

        # Il report del curatore Uffizi non vede le domande del MANN
        uff_rep = (await self.client.get("/api/curator/report", headers=self.uffizi_curator)).json()
        self.assertEqual(uff_rep["museum_id"], "uffizi")
        self.assertEqual(uff_rep["total_questions"], 0)

    async def test_custom_voice_tour_plan_filters_invalid_ids(self):
        from app.llm import LlmResult

        mann = await self.catalog("mann")
        exhibited_ids = [a["id"] for a in mann.values() if a["status"] == "exhibited"][:3]
        uffizi_id = next(iter((await self.catalog("uffizi")).keys()))
        fake_json = (
            '{"title":"Miti del MANN in famiglia","tone":"kids","estimated_minutes":40,'
            f'"rationale":"Percorso sui miti per bambini.","artwork_ids":[{exhibited_ids[2]}, {uffizi_id}, 999999, {exhibited_ids[0]}]}}'
        )
        fake_res = LlmResult(
            text=fake_json,
            provider="groq",
            model="openai/gpt-oss-20b",
            latency_ms=65,
        )
        with patch("app.routers.tours.generate_text", return_value=fake_res):
            res = await self.client.post(
                "/api/tours/custom-plan",
                json={
                    "museum_id": "mann",
                    "request_text": "Ho 40 minuti, sono con un bambino, ci piacciono i miti",
                },
            )
        self.assertEqual(res.status_code, 200)
        body = res.json()
        self.assertEqual(body["tone"], "kids")
        self.assertEqual(body["estimated_minutes"], 40)
        self.assertNotIn(uffizi_id, body["artwork_ids"])
        self.assertNotIn(999999, body["artwork_ids"])
        self.assertEqual(set(body["artwork_ids"]), {exhibited_ids[0], exhibited_ids[2]})

    async def test_image_proxy_blocks_ssrf_hostname_bypass(self):
        seed = next(iter((await self.catalog("mann")).values()))
        created = await self.client.post(
            "/api/curator/artworks",
            headers=self.curator,
            json={
                **seed,
                "code": "MANN-SSRF-TEST",
                "image_url": "http://192.168.1.1/x.jpg?://upload.wikimedia.org/",
            },
        )
        self.assertEqual(created.status_code, 201)
        art_id = created.json()["id"]
        res = await self.client.get(f"/api/artworks/{art_id}/image")
        self.assertEqual(res.status_code, 404)

    def test_parse_json_draft_handles_noisy_llm_output(self):
        from app.llm import parse_json_draft

        noisy = (
            "Ecco la bozza richiesta:\n"
            "```json\n"
            '{"summary": "Sintesi chiara dell\'opera.", '
            '"description": "Descrizione completa e accurata basata sulle fonti."}\n'
            "```\n"
            "Fammi sapere se serve altro."
        )
        summary, description = parse_json_draft(noisy, "Titolo Fallback")
        self.assertEqual(summary, "Sintesi chiara dell'opera.")
        self.assertEqual(description, "Descrizione completa e accurata basata sulle fonti.")

    async def test_wikipedia_extract_falls_back_to_search(self):
        from app.routers.curator import _fetch_wikipedia_extract

        class FakeResp:
            def __init__(self, status_code: int, payload: dict):
                self.status_code = status_code
                self._payload = payload

            def json(self):
                return self._payload

        class FakeAsyncClient:
            def __init__(self, *args, **kwargs):
                pass

            async def __aenter__(self):
                return self

            async def __aexit__(self, exc_type, exc, tb):
                return False

            async def get(self, url: str, params: dict | None = None):
                if "page/summary/Opera_Sconosciuta" in url:
                    return FakeResp(404, {})
                if "w/api.php" in url:
                    return FakeResp(
                        200,
                        {
                            "query": {
                                "search": [
                                    {"title": "Pagina Ambigua"},
                                    {"title": "Opera Reale"},
                                ]
                            }
                        },
                    )
                if "page/summary/Pagina_Ambigua" in url:
                    return FakeResp(
                        200,
                        {"type": "disambiguation", "extract": "Può riferirsi a più voci."},
                    )
                if "page/summary/Opera_Reale" in url:
                    return FakeResp(
                        200,
                        {"type": "standard", "extract": "Estratto valido dell'opera reale."},
                    )
                return FakeResp(404, {})

        with patch("app.routers.curator.httpx.AsyncClient", FakeAsyncClient):
            extract = await _fetch_wikipedia_extract("Opera Sconosciuta", "Autore Test")
        self.assertEqual(extract, "Estratto valido dell'opera reale.")
