import unittest
from unittest.mock import patch

from app import main


class HealthEndpointTest(unittest.TestCase):
    def test_health_reports_the_model_for_the_selected_provider(self):
        cases = (
            ("groq", "openai/gpt-oss-20b"),
            ("gemini", "gemini-2.5-flash"),
            ("local", "qwen3.5:4b-q4_K_M"),
            ("LOCAL", "qwen3.5:4b-q4_K_M"),
            ("unsupported-provider", None),
        )

        with (
            patch.object(main, "LLM_MODEL", "openai/gpt-oss-20b"),
            patch.object(main, "GEMINI_MODEL", "gemini-2.5-flash"),
            patch.object(main, "LOCAL_LLM_MODEL", "qwen3.5:4b-q4_K_M"),
        ):
            for provider, expected_model in cases:
                with self.subTest(provider=provider):
                    with patch.object(main, "LLM_PROVIDER", provider):
                        payload = main.health()

                    self.assertEqual(payload["status"], "ok")
                    self.assertEqual(payload["llm_provider"], provider)
                    self.assertEqual(payload["llm_model"], expected_model)


if __name__ == "__main__":
    unittest.main()
