"""OpenAI embedding provider."""

from typing import Any, Dict, List, Optional

from langchain_core.embeddings import Embeddings
from loguru import logger
from openai import OpenAI

from ....config.thread_settings import get_setting_from_snapshot
from ..base import BaseEmbeddingProvider


class CloudAPIEmbeddings(Embeddings):
    def __init__(self, api_key: str, model: str, base_url: str = ""):
        client_kwargs = {"api_key": api_key}
        if base_url:
            client_kwargs["base_url"] = base_url
        self.client = OpenAI(**client_kwargs)
        self.model = model

    def _embed(self, texts: List[str], input_type: str) -> List[List[float]]:
        extra_body = None
        if self.model.startswith("nvidia/"):
            extra_body = {"input_type": input_type}
        response = self.client.embeddings.create(
            model=self.model,
            input=texts,
            extra_body=extra_body,
        )
        return [item.embedding for item in response.data]

    def embed_documents(self, texts: List[str]) -> List[List[float]]:
        return self._embed(texts, "passage")

    def embed_query(self, text: str) -> List[float]:
        return self._embed([text], "query")[0]


class OpenAIEmbeddingsProvider(BaseEmbeddingProvider):
    """
    OpenAI embedding provider.

    Uses cloud OpenAI-compatible APIs for embeddings.
    Requires API key.
    """

    provider_name = "OpenAI"
    provider_key = "OPENAI"
    requires_api_key = True
    supports_local = False
    default_model = "text-embedding-3-small"  # type: ignore[assignment]

    @classmethod
    def create_embeddings(
        cls,
        model: Optional[str] = None,
        settings_snapshot: Optional[Dict[str, Any]] = None,
        **kwargs,
    ) -> Embeddings:
        """
        Create OpenAI embeddings instance.

        Args:
            model: Model name (defaults to text-embedding-3-small)
            settings_snapshot: Optional settings snapshot
            **kwargs: Additional parameters (api_key, etc.)

        Returns:
            OpenAIEmbeddings instance

        Raises:
            ValueError: If API key is not configured
        """
        api_key = kwargs.get("api_key")
        if api_key is None:
            api_key = get_setting_from_snapshot(
                "embeddings.openai.api_key",
                default="",
                settings_snapshot=settings_snapshot,
            )

        if not api_key:
            logger.error("Cloud embeddings API key not found in settings")
            raise ValueError(
                "Cloud embeddings API key not configured. "
                "Please set embeddings.openai.api_key in settings."
            )

        # Get model from settings if not specified
        if model is None:
            model = get_setting_from_snapshot(
                "embeddings.openai.model",
                default=cls.default_model,
                settings_snapshot=settings_snapshot,
            )

        # Get optional parameters
        base_url = kwargs.get("base_url")
        if base_url is None:
            base_url = get_setting_from_snapshot(
                "embeddings.openai.base_url",
                default="",
                settings_snapshot=settings_snapshot,
            )

        dimensions = kwargs.get("dimensions")
        if dimensions is None:
            dimensions = get_setting_from_snapshot(
                "embeddings.openai.dimensions",
                default="",
                settings_snapshot=settings_snapshot,
            )

        logger.info(f"Creating CloudAPIEmbeddings with model={model}")
        if dimensions and not str(model).startswith("text-embedding-3"):
            logger.warning("Ignoring dimensions for non text-embedding-3 model")

        return CloudAPIEmbeddings(
            api_key=str(api_key),
            model=str(model),
            base_url=str(base_url or ""),
        )

    @classmethod
    def is_available(
        cls, settings_snapshot: Optional[Dict[str, Any]] = None
    ) -> bool:
        """Check if OpenAI embeddings are available."""
        try:
            # Check for API key
            api_key = get_setting_from_snapshot(
                "embeddings.openai.api_key",
                default="",
                settings_snapshot=settings_snapshot,
            )
            return bool(api_key)
        except Exception:
            logger.debug(
                "Error checking OpenAI embedding availability", exc_info=True
            )
            return False

    @classmethod
    def get_available_models(
        cls, settings_snapshot: Optional[Dict[str, Any]] = None
    ) -> List[Dict[str, str]]:
        """Get list of available OpenAI embedding models from API."""
        try:
            from openai import OpenAI

            # Get API key
            api_key = get_setting_from_snapshot(
                "embeddings.openai.api_key",
                default="",
                settings_snapshot=settings_snapshot,
            )

            if not api_key:
                logger.warning("Cloud embeddings API key not configured")
                return []

            base_url = get_setting_from_snapshot(
                "embeddings.openai.base_url",
                default="",
                settings_snapshot=settings_snapshot,
            )
            configured_model = get_setting_from_snapshot(
                "embeddings.openai.model",
                default="",
                settings_snapshot=settings_snapshot,
            )

            client_kwargs = {"api_key": api_key}
            if base_url:
                client_kwargs["base_url"] = base_url
            client = OpenAI(**client_kwargs)
            models_response = client.models.list()

            unavailable_models = {
                "nvidia/embed-qa-4",
                "nvidia/llama-3.2-nemoretriever-1b-vlm-embed-v1",
                "nvidia/llama-3.2-nv-embedqa-1b-v1",
                "nvidia/nv-embedqa-mistral-7b-v2",
                "snowflake/arctic-embed-l",
            }
            embedding_models = []
            seen = set()
            if configured_model:
                model_id = str(configured_model).strip()
                if model_id and model_id not in unavailable_models:
                    embedding_models.append({"value": model_id, "label": model_id})
                    seen.add(model_id)

            for model in models_response.data:
                model_id = model.id
                model_id_lower = model_id.lower()
                if model_id in seen or model_id in unavailable_models:
                    continue
                if "embedding" in model_id_lower or "embed" in model_id_lower:
                    embedding_models.append(
                        {
                            "value": model_id,
                            "label": model_id,
                        }
                    )
                    seen.add(model_id)

            return embedding_models

        except Exception:
            logger.exception("Error fetching OpenAI embedding models")
            return []
