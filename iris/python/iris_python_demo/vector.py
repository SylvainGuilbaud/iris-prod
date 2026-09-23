import os
import json
import uuid

import iris
from openai import AzureOpenAI


def _is_placeholder(value):
    return "<" in value and ">" in value


def _required_env(name, invalid_names):
    value = os.environ.get(name, "").strip()
    if not value or _is_placeholder(value):
        invalid_names.append(name)
    return value


class VectorSearch:

    def __init__(self, table_name="Demo_Vector.Document", model="text-embedding-3-large", dimension=3072):
        self.table_name = table_name
        self.model = model
        self.dimension = dimension
        invalid_names = []
        api_key = _required_env("AZURE_OPENAI_API_KEY", invalid_names)
        azure_endpoint = _required_env("AZURE_OPENAI_ENDPOINT", invalid_names)
        deployment = _required_env("AZURE_OPENAI_EMBEDDING_DEPLOYMENT", invalid_names)
        if invalid_names:
            names = ", ".join(invalid_names)
            raise RuntimeError(f"Invalid Azure OpenAI configuration: set {names} in .env and restart the containers")
        self.deployment = deployment
        self.client = AzureOpenAI(
            api_key=api_key,
            azure_endpoint=azure_endpoint,
            api_version=os.environ.get("AZURE_OPENAI_API_VERSION", "2024-12-01-preview"),
        )

    def _embed(self, text):
        response = self.client.embeddings.create(input=text, model=self.deployment)
        return response.data[0].embedding

    def add_document(self, text, metadata=None):
        uid = str(uuid.uuid4())[:40]
        embedding = self._embed(text)
        metadata_str = json.dumps(metadata) if metadata else "{}"

        sql = (
            f"INSERT INTO {self.table_name} "
            f"(uid, document, embedding, timestamp, metadata) "
            f"VALUES (?, ?, TO_VECTOR(?, DOUBLE, {self.dimension}), CURRENT_TIMESTAMP, ?)"
        )
        stmt = iris.sql.prepare(sql)
        stmt.execute(uid, text, str(embedding), metadata_str)
        return uid

    def search(self, query, k=5, threshold=0.3):
        query_embedding = self._embed(query)
        embedding_str = str(query_embedding)

        sql = (
            f"SELECT TOP ? uid, document, metadata, "
            f"VECTOR_DOT_PRODUCT(embedding, TO_VECTOR(?, DOUBLE, {self.dimension})) AS score "
            f"FROM {self.table_name} "
            f"WHERE VECTOR_DOT_PRODUCT(embedding, TO_VECTOR(?, DOUBLE, {self.dimension})) > ? "
            f"ORDER BY VECTOR_DOT_PRODUCT(embedding, TO_VECTOR(?, DOUBLE, {self.dimension})) DESC"
        )
        stmt = iris.sql.prepare(sql)
        rs = stmt.execute(k, embedding_str, embedding_str, threshold, embedding_str)

        results = []
        for row in rs:
            results.append({
                "uid": row[0],
                "document": row[1],
                "metadata": json.loads(row[2]) if row[2] else {},
                "score": row[3],
            })
        return results

    def get_all(self):
        sql = f"SELECT uid, document, metadata, timestamp FROM {self.table_name} ORDER BY timestamp DESC"
        rs = iris.sql.exec(sql)

        results = []
        for row in rs:
            results.append({
                "uid": row[0],
                "document": row[1],
                "metadata": json.loads(row[2]) if row[2] else {},
                "timestamp": str(row[3]) if row[3] else None,
            })
        return results

    def delete(self, uid):
        sql = f"DELETE FROM {self.table_name} WHERE uid = ?"
        stmt = iris.sql.prepare(sql)
        stmt.execute(uid)
        return True
