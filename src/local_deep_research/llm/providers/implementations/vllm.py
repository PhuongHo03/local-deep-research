"""vLLM LLM provider for Local Deep Research."""

from ....config.thread_settings import get_setting_from_snapshot
from ....utilities.url_utils import normalize_url
from ..openai_base import OpenAICompatibleProvider


class VLLMProvider(OpenAICompatibleProvider):
    """vLLM provider using the OpenAI-compatible API."""

    provider_name = "vLLM"
    api_key_setting = None  # type: ignore[assignment]
    url_setting = "llm.openai_endpoint.local.url"  # type: ignore[assignment]
    default_base_url = "http://localhost:8000/v1"
    default_model = ""

    provider_key = "VLLM"
    company_name = "vLLM"
    is_cloud = False

    _API_KEY_PATH = "llm.openai_endpoint.local.api_key"
    _MODEL_PATH = "llm.openai_endpoint.local.model"

    @classmethod
    def create_llm(cls, model_name=None, temperature=0.7, **kwargs):
        settings_snapshot = kwargs.get("settings_snapshot")

        vllm_model = get_setting_from_snapshot(
            cls._MODEL_PATH,
            "",
            settings_snapshot=settings_snapshot,
        )
        if vllm_model and str(vllm_model).strip():
            model_name = str(vllm_model).strip()

        vllm_url = get_setting_from_snapshot(
            cls.url_setting,
            cls.default_base_url,
            settings_snapshot=settings_snapshot,
        )
        api_key = get_setting_from_snapshot(
            cls._API_KEY_PATH,
            "",
            settings_snapshot=settings_snapshot,
        )

        kwargs["base_url"] = normalize_url(vllm_url)
        kwargs["api_key"] = api_key or "not-required"  # gitleaks:allow
        return super()._create_llm_instance(model_name, temperature, **kwargs)

    @classmethod
    def is_available(cls, settings_snapshot=None):
        try:
            from ....security import safe_get

            vllm_url = get_setting_from_snapshot(
                cls.url_setting,
                cls.default_base_url,
                settings_snapshot=settings_snapshot,
            )
            api_key = get_setting_from_snapshot(
                cls._API_KEY_PATH,
                "",
                settings_snapshot=settings_snapshot,
            )
            headers = {}
            if api_key and str(api_key).strip():
                headers["Authorization"] = f"Bearer {str(api_key).strip()}"

            response = safe_get(
                f"{normalize_url(vllm_url)}/models",
                timeout=1,
                headers=headers,
                allow_localhost=True,
                allow_private_ips=True,
            )
            return response.status_code == 200
        except Exception:
            return False

    @classmethod
    def requires_auth_for_models(cls):
        return False

    @classmethod
    def list_models_for_api(cls, api_key=None, base_url=None):
        if not api_key:
            raw = get_setting_from_snapshot(
                cls._API_KEY_PATH,
                "",
                settings_snapshot=None,
            )
            api_key = str(raw or "").strip() or None

        if not base_url:
            base_url = get_setting_from_snapshot(
                cls.url_setting,
                cls.default_base_url,
                settings_snapshot=None,
            )

        return super().list_models_for_api(api_key=api_key, base_url=base_url)
