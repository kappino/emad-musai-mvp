import unittest
from unittest.mock import patch

from app import llm


class FakeResponse:
    def raise_for_status(self):
        return None

    def json(self):
        return {
            "message": {"role": "assistant", "content": "Risposta di prova."},
            "prompt_eval_count": 12,
            "eval_count": 8,
        }


class FakeAsyncClient:
    last_request = None
    last_timeout = None

    def __init__(self, timeout):
        type(self).last_timeout = timeout

    async def __aenter__(self):
        return self

    async def __aexit__(self, exc_type, exc, tb):
        return False

    async def post(self, url, headers, json):
        type(self).last_request = {"url": url, "headers": headers, "json": json}
        return FakeResponse()


class OllamaProviderTest(unittest.IsolatedAsyncioTestCase):
    async def test_local_provider_uses_native_chat_and_disables_thinking(self):
        with (
            patch("app.llm.httpx.AsyncClient", FakeAsyncClient),
            patch("app.llm.LOCAL_LLM_BASE_URL", "http://ollama.internal:11435"),
            patch("app.llm.LOCAL_LLM_MODEL", "qwen3.5:4b-q4_K_M"),
            patch("app.llm.LOCAL_LLM_TIMEOUT_SECONDS", 60),
            patch("app.llm.LOCAL_LLM_NUM_PREDICT", 256),
            patch("app.llm._record_metric"),
        ):
            result = await llm.generate_text(
                task_type="test",
                system_prompt="Sei un assistente.",
                user_prompt="Definisci un museo.",
                provider_override="local",
            )

        request = FakeAsyncClient.last_request
        self.assertEqual(request["url"], "http://ollama.internal:11435/api/chat")
        self.assertEqual(request["json"]["model"], "qwen3.5:4b-q4_K_M")
        self.assertFalse(request["json"]["think"])
        self.assertFalse(request["json"]["stream"])
        self.assertEqual(request["json"]["options"]["num_predict"], 256)
        self.assertEqual(FakeAsyncClient.last_timeout, 60)
        self.assertEqual(result.text, "Risposta di prova.")
        self.assertEqual(result.prompt_tokens, 12)
        self.assertEqual(result.completion_tokens, 8)

    async def test_local_provider_requests_json_format_when_needed(self):
        with (
            patch("app.llm.httpx.AsyncClient", FakeAsyncClient),
            patch("app.llm.LOCAL_LLM_BASE_URL", "http://ollama.internal:11435"),
            patch("app.llm.LOCAL_LLM_MODEL", "qwen3.5:4b-q4_K_M"),
            patch("app.llm._record_metric"),
        ):
            await llm.generate_text(
                task_type="test",
                system_prompt="Rispondi in JSON.",
                user_prompt="Crea un oggetto JSON.",
                provider_override="local",
                json_mode=True,
            )

        self.assertEqual(FakeAsyncClient.last_request["json"]["format"], "json")


if __name__ == "__main__":
    unittest.main()
