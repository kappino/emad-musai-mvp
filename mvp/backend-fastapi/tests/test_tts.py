import unittest
from unittest.mock import patch

import httpx

from app import deps, main


class FakeCommunicate:
    def __init__(self, text, voice, rate):
        self.text = text
        self.voice = voice
        self.rate = rate

    async def stream(self):
        yield {"type": "audio", "data": b"fake-mp3"}


class TtsEndpointTest(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        deps._rate_buckets.clear()
        main._tts_cache.clear()
        self.client = await self.enterAsyncContext(
            httpx.AsyncClient(
                transport=httpx.ASGITransport(app=main.app),
                base_url="http://test",
            )
        )

    async def asyncTearDown(self):
        main._tts_cache.clear()

    async def test_tts_uses_the_voice_for_the_requested_language(self):
        requested_voices = []

        def fake_communicate(text, voice, rate):
            requested_voices.append((text, voice, rate))
            return FakeCommunicate(text, voice, rate)

        expected = {
            "it": "it-IT-IsabellaNeural",
            "en": "en-US-AriaNeural",
            "es": "es-ES-ElviraNeural",
            "fr": "fr-FR-DeniseNeural",
        }

        with patch("app.main.edge_tts.Communicate", side_effect=fake_communicate):
            for language in expected:
                response = await self.client.post(
                    "/api/tts",
                    json={"text": "Test audio", "language": language},
                )

                self.assertEqual(response.status_code, 200)
                self.assertEqual(response.headers["content-type"], "audio/mpeg")
                self.assertEqual(response.content, b"fake-mp3")

        self.assertEqual(
            requested_voices,
            [("Test audio", voice, "+0%") for voice in expected.values()],
        )


if __name__ == "__main__":
    unittest.main()
