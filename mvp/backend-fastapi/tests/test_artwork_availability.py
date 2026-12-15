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

    async def test_mann_audioguide_seed_does_not_overwrite_curator_mapping_on_restart(self):
        with database.get_db() as conn:
            conn.execute(
                """
                UPDATE artworks
                SET room = ?, floor = ?, floor_label = ?, map_x = ?, map_y = ?
                WHERE museum_id = 'mann' AND code = 'MANN-6001'
                """,
                ("Sala corretta dal curatore", 0, "Livello 0", 0.123, 0.456),
            )

        # La seconda inizializzazione deve essere idempotente rispetto
        # ai dati editoriali modificati dopo l'applicazione del seed.
        database.init_db()

        with database.get_db() as conn:
            row = conn.execute(
                """
                SELECT room, floor, map_x, map_y
                FROM artworks
                WHERE museum_id = 'mann' AND code = 'MANN-6001'
                """
            ).fetchone()

        self.assertEqual(row["room"], "Sala corretta dal curatore")
        self.assertEqual(row["floor"], 0)
        self.assertAlmostEqual(row["map_x"], 0.123)
        self.assertAlmostEqual(row["map_y"], 0.456)

    async def test_opendata_room_migration_restores_provisional_room_labels(self):
        with database.get_db() as conn:
            conn.execute(
                """
                UPDATE artworks
                SET room = 'Da posizionare (Open Data)'
                WHERE museum_id = 'mann' AND code = 'MANN-149425'
                """
            )
            conn.execute(
                "DELETE FROM seed_migrations WHERE name = ?",
                ("mann_opendata_rooms_v1",),
            )

        database.init_db()

        with database.get_db() as conn:
            row = conn.execute(
                "SELECT room FROM artworks WHERE museum_id = 'mann' AND code = 'MANN-149425'"
            ).fetchone()

        self.assertEqual(row["room"], "Sala 2 · Collezione Farnese (Open Data)")

    async def test_official_transcripts_are_not_duplicated_in_artwork_descriptions(self):
        with database.get_db() as conn:
            duplicated = conn.execute(
                """
                SELECT COUNT(*)
                FROM artworks
                WHERE museum_id = 'mann'
                  AND description LIKE '%[Audioguida MANN]%'
                """
            ).fetchone()[0]
        self.assertEqual(duplicated, 0)

    async def test_official_mann_guide_imports_43_ordered_stops_and_transcripts(self):
        with database.get_db() as conn:
            guide = conn.execute(
                "SELECT * FROM official_tours WHERE id = ?",
                ("mann-elis-audio-guide-en",),
            ).fetchone()
            rows = conn.execute(
                """
                SELECT sequence, artwork_id, video_title, duration_seconds, transcript,
                       map_marker_page, map_marker_number
                FROM official_tour_stops
                WHERE tour_id = ?
                ORDER BY sequence ASC
                """,
                ("mann-elis-audio-guide-en",),
            ).fetchall()

        self.assertIsNotNone(guide)
        self.assertEqual(guide["stop_count"], 43)
        self.assertEqual(len(rows), 43)
        self.assertEqual([row["sequence"] for row in rows], list(range(1, 44)))
        self.assertTrue(all(row["transcript"].strip() for row in rows))
        self.assertEqual(sum(row["duration_seconds"] or 0 for row in rows), 7588)
        self.assertEqual(sum(row["duration_seconds"] is None for row in rows), 1)
        self.assertEqual(sum(row["map_marker_number"] is not None for row in rows), 26)
        self.assertEqual(rows[0]["video_title"], "HISTORY OF THE MUSEUM")
        self.assertEqual(rows[-1]["video_title"], "MAGICAL STATUE")

        api_tours = await self.client.get("/api/tours", params={"museum_id": "mann"})
        self.assertEqual(api_tours.status_code, 200)
        official = next(
            tour for tour in api_tours.json()
            if tour["title"] == "Benvenuto al MANN · Giro Completo"
        )
        self.assertEqual(
            official["artwork_ids"],
            [int(row["artwork_id"]) for row in rows],
        )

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
        self.assertEqual(len(await self.catalog("mann")), 153)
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

    async def test_ask_uses_elisa_transcript_as_primary_source_for_mann(self):
        from app.llm import LlmResult

        mann = await self.catalog("mann")
        hercules = next(a for a in mann.values() if a["code"] == "MANN-6001")
        fake_res = LlmResult(
            text="Ercole compì le dodici fatiche.",
            provider="groq",
            model="openai/gpt-oss-20b",
            latency_ms=41,
        )
        with patch(
            "app.routers.artworks.generate_text",
            return_value=fake_res,
        ) as mock_gen:
            response = await self.client.post(
                f"/api/artworks/{hercules['id']}/ask",
                json={"question": "Quali sono le fatiche di Ercole?"},
            )

        self.assertEqual(response.status_code, 200)
        system_prompt = mock_gen.call_args.kwargs["system_prompt"]
        self.assertIn("SCHEDA UFFICIALE", system_prompt)
        self.assertIn("FONTE PRIMARIA — VIDEO UFFICIALE E.LIS.A.", system_prompt)
        self.assertIn("Hesperides apples", system_prompt)

    async def test_global_assistant_uses_catalog_summary_and_relevant_elisa_transcript(self):
        from app.llm import LlmResult

        fake_res = LlmResult(
            text="L'Ercole Farnese è una scultura monumentale.",
            provider="groq",
            model="openai/gpt-oss-20b",
            latency_ms=44,
        )
        with patch(
            "app.routers.assistant.generate_text",
            return_value=fake_res,
        ) as mock_gen:
            response = await self.client.post(
                "/api/assistant/chat",
                json={
                    "museum_id": "mann",
                    "message": "Vorrei conoscere l'Ercole Farnese",
                },
            )

        self.assertEqual(response.status_code, 200)
        system_prompt = mock_gen.call_args.kwargs["system_prompt"]
        self.assertIn("Scheda: Statua colossale", system_prompt)
        self.assertIn("FONTE PRIMARIA — TRASCRIZIONI VIDEO UFFICIALI E.LIS.A.", system_prompt)
        self.assertIn("FARNESE HERCULES", system_prompt)
        self.assertIn("Hesperides apples", system_prompt)

    async def test_narrate_tour_stop_includes_next_stop_and_floor_change(self):
        from app.llm import LlmResult

        mann = await self.catalog("mann")
        floor0 = next(a for a in mann.values() if a["code"] == "MANN-6001")
        floor1 = next(a for a in mann.values() if a["code"] == "MANN-10020")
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
            self.assertIn("FONTE PRIMARIA — VIDEO UFFICIALE E.LIS.A.", sys_prompt)
            self.assertIn("Hesperides apples", sys_prompt)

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

        tours_response = await self.client.get(
            "/api/tours", params={"museum_id": "mann"}
        )
        self.assertEqual(tours_response.status_code, 200)
        official_tour = next(
            tour for tour in tours_response.json()
            if tour["title"] == "Benvenuto al MANN · Giro Completo"
        )
        official_ids = official_tour["artwork_ids"]
        uffizi_id = next(iter((await self.catalog("uffizi")).keys()))
        fake_json = (
            '{"title":"Miti del MANN in famiglia","tone":"kids","estimated_minutes":40,'
            f'"rationale":"Percorso sui miti per bambini.","artwork_ids":[{official_ids[2]}, {uffizi_id}, 999999, {official_ids[0]}]}}'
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
        # L'LLM restituisce la seconda tappa prima della prima:
        # l'API deve normalizzare l'ordine alla playlist ufficiale.
        self.assertEqual(body["artwork_ids"], [official_ids[0], official_ids[2]])

    async def test_mann_custom_plan_fails_closed_when_llm_returns_no_valid_stops(self):
        from app.llm import LlmResult

        fake_res = LlmResult(
            text='{"title":"Percorso vuoto","tone":"standard","artwork_ids":[]}',
            provider="groq",
            model="openai/gpt-oss-20b",
            latency_ms=20,
        )
        with patch("app.routers.tours.generate_text", return_value=fake_res):
            response = await self.client.post(
                "/api/tours/custom-plan",
                json={"museum_id": "mann", "request_text": "Vorrei un percorso breve"},
            )

        self.assertEqual(response.status_code, 502)
        self.assertIn("guida ufficiale MANN", response.json()["detail"])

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

    async def test_routing_optimizes_room_order_without_backtracking(self):
        mann = {a["code"]: a for a in (await self.catalog("mann")).values()}
        # Seleziona in ordine sparso: Toro (Sala 16), Atlante (Sala 1), Ercole (Sala 11)
        toro = mann["MANN-6002"]["id"]
        atlante = mann["MANN-6374"]["id"]
        ercole = mann["MANN-6001"]["id"]

        res = await self.client.post(
            "/api/route",
            json={"artwork_ids": [toro, atlante, ercole]},
        )
        self.assertEqual(res.status_code, 200)
        stops = res.json()["stops"]
        self.assertEqual(len(stops), 3)
        ordered_codes = [s["artwork"]["code"] for s in stops]
        # Dall'atrio deve seguire l'ordine topologico Sala 1 -> Sala 11 -> Sala 16 senza backtracking
        self.assertEqual(ordered_codes, ["MANN-6374", "MANN-6001", "MANN-6002"])
        for s in stops:
            self.assertTrue(len(s["path_from_prev"]) >= 1)

    async def test_routing_accessible_avoids_stairs(self):
        mann = {a["code"]: a for a in (await self.catalog("mann")).values()}
        ercole = mann["MANN-6001"]["id"]  # Livello 0
        alessandro = mann["MANN-10020"]["id"]  # Livello 1

        res = await self.client.post(
            "/api/route",
            json={"artwork_ids": [ercole, alessandro], "accessible": True},
        )
        self.assertEqual(res.status_code, 200)
        stops = res.json()["stops"]
        all_nodes = [n for s in stops for n in s["path_from_prev"]]
        self.assertFalse(any(n.startswith("scalone_") for n in all_nodes))
        self.assertTrue(any(n.startswith("ascensore_") for n in all_nodes))

    async def test_routing_fallback_for_unknown_room(self):
        mann = {a["code"]: a for a in (await self.catalog("mann")).values()}
        seed = mann["MANN-6001"]
        created = await self.client.post(
            "/api/curator/artworks",
            headers=self.curator,
            json={
                **seed,
                "code": "MANN-TMP-ROOM",
                "title": "Reperto Sala Temporanea",
                "room": "Sala Speciale Temporanea",
                "floor": 0,
            },
        )
        self.assertEqual(created.status_code, 201)
        tmp_id = created.json()["id"]

        res = await self.client.post(
            "/api/route",
            json={"artwork_ids": [seed["id"], tmp_id]},
        )
        self.assertEqual(res.status_code, 200)
        body = res.json()
        self.assertEqual(body["available_count"], 2)
        returned_ids = {s["artwork"]["id"] for s in body["stops"]}
        self.assertIn(tmp_id, returned_ids)

    async def test_curator_map_nodes_and_edges_crud_and_isolation(self):
        n1 = await self.client.post(
            "/api/curator/map/nodes",
            headers=self.curator,
            json={"floor": 0, "label": "Ingresso Test", "node_type": "entrance", "x": 0.5, "y": 0.8},
        )
        self.assertEqual(n1.status_code, 201)
        n2 = await self.client.post(
            "/api/curator/map/nodes",
            headers=self.curator,
            json={"floor": 0, "label": "Sala 11", "node_type": "room", "x": 0.9, "y": 0.77, "radius": 0.06},
        )
        self.assertEqual(n2.status_code, 201)

        edge = await self.client.post(
            "/api/curator/map/edges",
            headers=self.curator,
            json={"from_node_id": n1.json()["id"], "to_node_id": n2.json()["id"], "weight": 15.0},
        )
        self.assertEqual(edge.status_code, 201)

        graph = await self.client.get("/api/curator/map/graph", headers=self.curator)
        self.assertEqual(graph.status_code, 200)
        self.assertEqual(len(graph.json()["nodes"]), 2)
        self.assertEqual(len(graph.json()["edges"]), 1)

        # Isolamento multi-museo: curatore Uffizi riceve 403 su nodi/archi MANN
        uff_headers = self.uffizi_curator
        del_edge = await self.client.delete(
            f"/api/curator/map/edges/{edge.json()['id']}", headers=uff_headers
        )
        self.assertEqual(del_edge.status_code, 403)
        del_node = await self.client.delete(
            f"/api/curator/map/nodes/{n1.json()['id']}", headers=uff_headers
        )
        self.assertEqual(del_node.status_code, 403)

    async def test_routing_uses_custom_db_graph_when_present(self):
        # Crea grafo custom MANN con ingresso -> ascensore_custom -> Sala 61 (e scala alternativa)
        ent = (await self.client.post(
            "/api/curator/map/nodes",
            headers=self.curator,
            json={"floor": 0, "node_key": "ingresso_custom", "label": "Ingresso", "node_type": "entrance", "x": 0.5, "y": 0.8},
        )).json()
        s11 = (await self.client.post(
            "/api/curator/map/nodes",
            headers=self.curator,
            json={"floor": 0, "node_key": "sala_11", "label": "Sala 11", "node_type": "room", "x": 0.9, "y": 0.77},
        )).json()
        stairs = (await self.client.post(
            "/api/curator/map/nodes",
            headers=self.curator,
            json={"floor": 0, "node_key": "scale_custom", "label": "Scale", "node_type": "stairs", "x": 0.5, "y": 0.5},
        )).json()
        elev = (await self.client.post(
            "/api/curator/map/nodes",
            headers=self.curator,
            json={"floor": 0, "node_key": "lift_custom", "label": "Ascensore", "node_type": "elevator", "x": 0.6, "y": 0.5},
        )).json()
        s61 = (await self.client.post(
            "/api/curator/map/nodes",
            headers=self.curator,
            json={"floor": 1, "node_key": "sala_61", "label": "Sala 61", "node_type": "room", "x": 0.2, "y": 0.3},
        )).json()

        await self.client.post("/api/curator/map/edges", headers=self.curator, json={"from_node_id": ent["id"], "to_node_id": s11["id"], "weight": 10.0})
        await self.client.post("/api/curator/map/edges", headers=self.curator, json={"from_node_id": s11["id"], "to_node_id": stairs["id"], "weight": 5.0, "requires_stairs": True})
        await self.client.post("/api/curator/map/edges", headers=self.curator, json={"from_node_id": stairs["id"], "to_node_id": s61["id"], "weight": 5.0, "requires_stairs": True})
        await self.client.post("/api/curator/map/edges", headers=self.curator, json={"from_node_id": s11["id"], "to_node_id": elev["id"], "weight": 20.0, "requires_stairs": False})
        await self.client.post("/api/curator/map/edges", headers=self.curator, json={"from_node_id": elev["id"], "to_node_id": s61["id"], "weight": 20.0, "requires_stairs": False})

        mann = {a["code"]: a for a in (await self.catalog("mann")).values()}
        res = await self.client.post(
            "/api/route",
            json={"artwork_ids": [mann["MANN-6001"]["id"], mann["MANN-10020"]["id"]], "accessible": True},
        )
        self.assertEqual(res.status_code, 200)
        all_nodes = [n for s in res.json()["stops"] for n in s["path_from_prev"]]
        self.assertIn("lift_custom", all_nodes)
        self.assertNotIn("scale_custom", all_nodes)


    def test_wikidata_qid_normalization_is_shared_and_strict(self):
        """Preview and import must apply exactly the same QID validation rule."""
        from app.routers.curator_opendata import _normalize_wikidata_qid

        self.assertEqual(_normalize_wikidata_qid(" q637248 "), "Q637248")
        self.assertEqual(_normalize_wikidata_qid("Q51252"), "Q51252")

        for invalid_value in ("", "Q", "Q12x", "https://www.wikidata.org/entity/Q637248", None):
            with self.subTest(value=invalid_value):
                self.assertEqual(_normalize_wikidata_qid(invalid_value), "")
