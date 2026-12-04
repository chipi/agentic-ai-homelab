"""
title: Image reader
description: The chat route's team pattern (docs/reference/x3-chat-model.md, C5): the text model never sees an image. Each image in a message goes to LiteLLM's `vision` alias with the question; the image is replaced by the vision model's reading, and the text model answers from it.
"""

import asyncio
import hashlib
import json
import urllib.request

from pydantic import BaseModel, Field

PROMPT = (
    "You are the eyes of an assistant that cannot see images. The user asked: {question}\n"
    "Describe this image so the assistant can answer. Transcribe every piece of visible text exactly, "
    "numbers included. Then describe what is shown: objects, people, layout, charts and their values, colours. "
    "Only state what is visible; never guess."
)


class Filter:
    class Valves(BaseModel):
        base_url: str = Field(default="https://litellm.tail6d0ed4.ts.net/v1")
        api_key: str = Field(default="")
        model: str = Field(default="vision")
        timeout: int = Field(default=90)

    def __init__(self):
        self.valves = self.Valves()
        # A conversation resends its earlier images every turn; each is read once.
        self._seen: dict[str, str] = {}

    def _read(self, url: str, question: str) -> str:
        body = {
            "model": self.valves.model,
            "temperature": 0,
            "max_tokens": 1200,
            "messages": [{"role": "user", "content": [
                {"type": "text", "text": PROMPT.format(question=question or "(no question, describe it)")},
                {"type": "image_url", "image_url": {"url": url}},
            ]}],
        }
        req = urllib.request.Request(
            self.valves.base_url.rstrip("/") + "/chat/completions",
            data=json.dumps(body).encode(),
            headers={"Content-Type": "application/json", "Authorization": f"Bearer {self.valves.api_key}"},
        )
        with urllib.request.urlopen(req, timeout=self.valves.timeout) as r:
            return json.loads(r.read())["choices"][0]["message"]["content"].strip()

    async def inlet(self, body: dict, __event_emitter__=None) -> dict:
        for message in body.get("messages") or []:
            content = message.get("content")
            if not isinstance(content, list):
                continue
            images = [p for p in content if p.get("type") == "image_url"]
            if not images:
                continue
            question = " ".join(p.get("text", "") for p in content if p.get("type") == "text").strip()
            readings = []
            for n, part in enumerate(images, 1):
                url = (part.get("image_url") or {}).get("url", "")
                key = hashlib.sha256((url + "\0" + question).encode()).hexdigest()
                if key not in self._seen:
                    if __event_emitter__:
                        await __event_emitter__({"type": "status", "data": {"description": f"Reading image {n}", "done": False}})
                    try:
                        self._seen[key] = await asyncio.to_thread(self._read, url, question)
                    except Exception as e:  # the text model says it could not read the image, instead of failing the chat
                        self._seen[key] = f"(the image could not be read: {type(e).__name__}: {e})"
                readings.append(f"[Image {n}, as read by the vision model]\n{self._seen[key]}")
            if __event_emitter__:
                await __event_emitter__({"type": "status", "data": {"description": "Image read", "done": True}})
            message["content"] = (question + "\n\n" if question else "") + "\n\n".join(readings)
        return body
