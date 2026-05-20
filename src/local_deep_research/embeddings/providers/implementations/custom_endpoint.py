"""Custom HTTP embedding endpoint provider."""

import os
from typing import Any, Dict, List, Optional

from langchain_core.embeddings import Embeddings
from loguru import logger

from ....config.thread_settings import get_setting_from_snapshot
from ....security import safe_post
from ..base import BaseEmbeddingProvider


class CustomEndpointEmbeddings(Embeddings):
    def __init__(self, url: str):
        self.url = url

    def embed_documents(self, texts: List[str]) -> List[List[float]]:
        response = safe_post(
            self.url,
            json={"texts": texts},
            timeout=60,
            allow_localhost=True,
            allow_private_ips=True,
        )
        response.raise_for_status()
        data = response.json()

        if isinstance(data, list):
            return data
        if "result" in data:
            return data["result"]
        if "embeddings" in data:
            return data["embeddings"]
        if "data" in data:
            return [item["embedding"] for item in data["data"]]
        if "embedding" in data:
            return [data["embedding"]]

        raise ValueError("Custom embedding endpoint returned no embeddings")

    def embed_query(self, text: str) -> List[float]:
        return self.embed_documents([text])[0]


def _get_custom_endpoint_url(settings_snapshot: Optional[Dict[str, Any]] = None) -> str:
    url = get_setting_from_snapshot(
        "embeddings.custom_endpoint.url",
        default="",
        settings_snapshot=settings_snapshot,
    )
    return str(url or os.getenv("LDR_EMBEDDINGS_CUSTOM_ENDPOINT_URL", "")).strip()


class CustomEndpointEmbeddingsProvider(BaseEmbeddingProvider):
    """Custom HTTP embedding endpoint provider."""

    provider_name = "Custom Endpoint"
    provider_key = "CUSTOM_ENDPOINT"
    requires_api_key = False
    supports_local = False
    default_model = "custom_endpoint"  # type: ignore[assignment]

    @classmethod
    def create_embeddings(
        cls,
        model: Optional[str] = None,
        settings_snapshot: Optional[Dict[str, Any]] = None,
        **kwargs,
    ) -> Embeddings:
        url = kwargs.get("url")
        if url is None:
            url = _get_custom_endpoint_url(settings_snapshot)

        if not url:
            raise ValueError("Custom embedding endpoint URL is not configured")

        logger.info(f"Creating custom endpoint embeddings with url={url}")
        return CustomEndpointEmbeddings(str(url))

    @classmethod
    def is_available(
        cls, settings_snapshot: Optional[Dict[str, Any]] = None
    ) -> bool:
        return bool(_get_custom_endpoint_url(settings_snapshot))

    @classmethod
    def get_available_models(
        cls, settings_snapshot: Optional[Dict[str, Any]] = None
    ) -> List[Dict[str, str]]:
        url = _get_custom_endpoint_url(settings_snapshot)
        return [
            {
                "value": url or cls.default_model,
                "label": url or "Custom endpoint",
            }
        ]

