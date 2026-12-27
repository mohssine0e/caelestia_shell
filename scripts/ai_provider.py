#!/usr/bin/env python3
"""Small shared provider call for scripts that need one AI answer.

Uses the same Gemini / Groq settings as the assistant (assistant_common.load_config).
"""

from __future__ import annotations

import sys


def run_provider(system_prompt: str, raw: str, fast: bool = False) -> tuple[str, str]:
    import assistant_api
    from assistant_common import load_config

    config = load_config()
    primary = str(config.get('primary', 'gemini')).lower()
    gemini_key = str(config.get('gemini_key', '')).strip()
    groq_key = str(config.get('groq_key', '')).strip()
    gemini_models = assistant_api.GEMINI_FAST_MODELS if fast else None
    groq_models = assistant_api.GROQ_FAST_MODELS if fast else None
    providers: list[tuple[str, str]] = []
    order = ('groq', 'gemini') if primary == 'groq' else ('gemini', 'groq')
    for name in order:
        key = groq_key if name == 'groq' else gemini_key
        if key:
            providers.append((name, key))
    if not providers:
        raise RuntimeError('Set a Gemini or Groq API key in the assistant settings first.')

    chunks: list[str] = []
    original_emit = assistant_api.emit
    assistant_api.emit = lambda item: chunks.append(str(item.get('text', ''))) if item.get('type') == 'chunk' else None
    last_error: Exception | None = None
    try:
        for provider, key in providers:
            chunks.clear()
            try:
                if provider == 'gemini':
                    assistant_api.stream_gemini(key, system_prompt, raw, models=gemini_models)
                else:
                    assistant_api.stream_groq(key, system_prompt, raw, models=groq_models)
                result = ''.join(chunks).strip()
                if not result:
                    raise RuntimeError('The AI provider returned an empty answer.')
                return result, provider
            except Exception as exc:  # provider fallback is intentional
                last_error = exc
        raise RuntimeError(f'AI call failed: {last_error}')
    finally:
        assistant_api.emit = original_emit


if __name__ == '__main__':
    if len(sys.argv) < 3:
        raise SystemExit('Usage: ai_provider.py <system-prompt> <user-text>')
    answer, name = run_provider(sys.argv[1], sys.argv[2])
    print(answer)
