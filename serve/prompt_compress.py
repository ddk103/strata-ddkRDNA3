"""Server-side prompt compression (opt-in by environment).

When a chat request carries a very large context, keep the last user question
intact and shrink the earlier context to the chunks that matter for that
question (BM25 over ~1200-character chunks), preserving their order.

    STRATA_PROMPT_COMPRESS=0.9          # fraction of the context REMOVED (0.9 = keep 10%)
    STRATA_PROMPT_COMPRESS_MIN=50000    # only compress above this many estimated tokens
    STRATA_PROMPT_COMPRESS_OFF=1        # hard off

Nothing here runs unless the request is above the threshold; small prompts are
returned untouched. Pure standard library.
"""
from __future__ import annotations

import math
import os
import re

WORD = re.compile(r"[A-Za-z0-9_]+")
CJK = re.compile(r"[\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff]+")

CHUNK_CHARS = 1200
MIN_CHUNK_CHARS = 120


def _ratio() -> float:
    try:
        return min(0.98, max(0.0, float(os.environ.get("STRATA_PROMPT_COMPRESS", "0.9"))))
    except ValueError:
        return 0.9


def _min_tokens() -> int:
    try:
        return max(1000, int(os.environ.get("STRATA_PROMPT_COMPRESS_MIN", "50000")))
    except ValueError:
        return 50000


def _off() -> bool:
    return os.environ.get("STRATA_PROMPT_COMPRESS_OFF", "") not in ("", "0", "false", "False")


def _tokenize(text: str) -> list[str]:
    toks = [w.lower() for w in WORD.findall(text)]
    for run in CJK.findall(text):
        if len(run) == 1:
            toks.append(run)
        else:
            toks.extend(run[i:i + 2] for i in range(len(run) - 1))
    return toks


def _estimate_tokens(text: str) -> int:
    """Rough but monotone: CJK ~1 char/token, ASCII ~4 chars/token."""
    cjk = len(CJK.findall(text) and "".join(CJK.findall(text)) or "")
    ascii_chars = max(0, len(text) - cjk)
    return int(cjk / 1.0 + ascii_chars / 4.0)


def _text_of(content) -> str:
    if isinstance(content, str):
        return content
    if isinstance(content, list):
        out = []
        for part in content:
            if isinstance(part, dict) and part.get("type") in ("text", "input_text"):
                t = part.get("text")
                if isinstance(t, str):
                    out.append(t)
        return "\n".join(out)
    return ""


def _split_long(p: str) -> list[str]:
    """A paragraph longer than CHUNK_CHARS is cut at spaces/sentence ends."""
    out, start = [], 0
    n = len(p)
    while start < n:
        end = min(n, start + CHUNK_CHARS)
        if end < n:
            window = p[max(start + CHUNK_CHARS // 2, end - 200):end]
            cut = -1
            for sep in ("\n", ". ", "。", "; ", ", ", " "):
                pos = window.rfind(sep)
                if pos >= 0:
                    cut = max(start + CHUNK_CHARS // 2, end - 200) + pos + len(sep)
                    break
            if cut > start:
                end = cut
        out.append(p[start:end])
        start = end
    return out


def _chunks(text: str) -> list[str]:
    paras = re.split(r"\n\s*\n", text)
    chunks, buf = [], ""
    for p in paras:
        p = p.strip("\n")
        if not p:
            continue
        if len(p) > CHUNK_CHARS:
            if len(buf) >= MIN_CHUNK_CHARS:
                chunks.append(buf)
                buf = ""
            chunks.extend(_split_long(p))
            continue
        if len(buf) + len(p) + 2 <= CHUNK_CHARS:
            buf = (buf + "\n\n" + p) if buf else p
        else:
            if len(buf) >= MIN_CHUNK_CHARS:
                chunks.append(buf)
            buf = p
    if len(buf) >= MIN_CHUNK_CHARS:
        chunks.append(buf)
    return chunks


def _select(chunks: list[str], question: str, budget_chars: int) -> tuple[list[int], int]:
    qt = _tokenize(question)
    if not qt:
        return list(range(len(chunks)))[:max(1, budget_chars // CHUNK_CHARS)], 0
    qset = set(qt)
    scored = []
    for i, ch in enumerate(chunks):
        ct = _tokenize(ch)
        if not ct:
            scored.append((0.0, i))
            continue
        hits = sum(1 for t in ct if t in qset)
        # BM25-lite: rare-term hits dominate, length normalised
        score = hits / math.sqrt(len(ct) + 1.0)
        scored.append((score, i))
    scored.sort(key=lambda x: -x[0])
    keep, used = [], 0
    for score, i in scored:
        if used >= budget_chars:
            break
        keep.append(i)
        used += len(chunks[i])
    keep.sort()
    return keep, len(chunks)


def maybe_compress(req: dict, log=None) -> dict:
    """Return req, shrunk in place when its context is above the threshold."""
    if _off():
        return req
    ratio = _ratio()
    if ratio <= 0.0:
        return req
    msgs = req.get("messages")
    if not isinstance(msgs, list) or len(msgs) < 1:
        return req

    # the question: the last user message
    q_idx = None
    for i in range(len(msgs) - 1, -1, -1):
        if isinstance(msgs[i], dict) and msgs[i].get("role") == "user":
            q_idx = i
            break
    if q_idx is None:
        return req

    question = _text_of(msgs[q_idx].get("content"))
    head = [_text_of(m.get("content")) for m in msgs[:q_idx] if isinstance(m, dict)]
    context = "\n\n".join(t for t in head if t)
    if not context:
        # a single (or trailing) user message that carries both the document and
        # the instruction: the instruction is the tail, the document is the head
        body, tail = _split_instruction(question)
        if len(body) < 4000:
            return req
        context, question = body, tail
        single = True
    else:
        single = False

    est_total = _estimate_tokens(context) + _estimate_tokens(question)
    if est_total < _min_tokens():
        return req

    keep_chars = max(2000, int(len(context) * (1.0 - ratio)))
    chunks = _chunks(context)
    keep, total = _select(chunks, question, keep_chars)
    if not keep or len(keep) >= total:
        return req
    kept = "\n\n".join(chunks[i] for i in keep)
    est_kept = _estimate_tokens(kept)

    marker = (f"[context compressed on the server: kept {len(keep)} of {total} sections, "
              f"selected by relevance to the question; about {est_kept} of {est_total} tokens]\n\n")
    if single:
        new_msgs = [dict(m) for m in msgs if isinstance(m, dict) and m.get("role") == "system"]
        new_msgs.append({"role": msgs[q_idx].get("role", "user"),
                         "content": marker + kept + "\n\n" + question})
    else:
        new_msgs = [dict(m) for m in msgs[:q_idx] if isinstance(m, dict) and m.get("role") == "system"]
        new_msgs.append({"role": "user", "content": marker + kept})
        new_msgs.extend(dict(m) for m in msgs[q_idx:])
    req = dict(req)
    req["messages"] = new_msgs
    if callable(log):
        log(f"prompt compress: ~{est_total} -> ~{est_kept} tokens "
            f"(removed {int(ratio * 100)}%, kept {len(keep)}/{total} sections)")
    return req


def _split_instruction(text: str) -> tuple[str, str]:
    """Split a long single message into (document, trailing instruction)."""
    limit = min(2000, max(200, len(text) // 10))
    cut = -1
    for sep in ("\n\n", "\n", "。", ". ", "! ", "? "):
        pos = text.rfind(sep, max(0, len(text) - limit))
        if pos > 0 and len(text) - pos <= limit:
            cut = pos + len(sep)
            break
    if cut <= 0:
        cut = len(text) - limit
    return text[:cut].rstrip(), text[cut:].strip()
