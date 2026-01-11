import math
from typing import Optional, Tuple

import torch
import torch.nn.functional as F


def _to_bhsd(x: torch.Tensor) -> Tuple[torch.Tensor, bool]:
    if x.dim() != 4:
        raise ValueError(f"expected 4D tensor, got {x.shape}")
    b, s, h, d = x.shape
    return x.permute(0, 2, 1, 3).contiguous(), True


def _to_bshd(x: torch.Tensor) -> torch.Tensor:
    return x.permute(0, 2, 1, 3).contiguous()


def flash_attn_func(
    q: torch.Tensor,
    k: torch.Tensor,
    v: torch.Tensor,
    dropout_p: float = 0.0,
    softmax_scale: Optional[float] = None,
    causal: bool = False,
    window_size: Tuple[int, int] = (-1, -1),
    alibi_slopes: Optional[torch.Tensor] = None,
    deterministic: bool = False,
):
    if window_size != (-1, -1):
        raise NotImplementedError("window_size is not supported in compat flash_attn")
    if alibi_slopes is not None:
        raise NotImplementedError("alibi_slopes is not supported in compat flash_attn")
    _ = deterministic

    if q.dim() == 3 and k.dim() == 3 and v.dim() == 3:
        q = q.unsqueeze(0)
        k = k.unsqueeze(0)
        v = v.unsqueeze(0)
        squeeze_b = True
    else:
        squeeze_b = False

    q_bhsd, _ = _to_bhsd(q)
    k_bhsd, _ = _to_bhsd(k)
    v_bhsd, _ = _to_bhsd(v)

    if softmax_scale is None:
        softmax_scale = 1.0 / math.sqrt(q_bhsd.shape[-1])

    out = F.scaled_dot_product_attention(
        q_bhsd,
        k_bhsd,
        v_bhsd,
        attn_mask=None,
        dropout_p=float(dropout_p),
        is_causal=bool(causal),
        scale=float(softmax_scale),
    )
    out = _to_bshd(out)
    if squeeze_b:
        out = out.squeeze(0)
    return out


def flash_attn_varlen_func(
    q: torch.Tensor,
    k: torch.Tensor,
    v: torch.Tensor,
    cu_seqlens_q: torch.Tensor,
    cu_seqlens_k: torch.Tensor,
    max_seqlen_q: int,
    max_seqlen_k: int,
    dropout_p: float = 0.0,
    softmax_scale: Optional[float] = None,
    causal: bool = False,
    window_size: Tuple[int, int] = (-1, -1),
    alibi_slopes: Optional[torch.Tensor] = None,
    deterministic: bool = False,
):
    if window_size != (-1, -1):
        raise NotImplementedError("window_size is not supported in compat flash_attn")
    if alibi_slopes is not None:
        raise NotImplementedError("alibi_slopes is not supported in compat flash_attn")
    _ = deterministic

    if q.dim() != 3 or k.dim() != 3 or v.dim() != 3:
        raise ValueError(f"expected q/k/v shape [total, heads, dim], got {q.shape} {k.shape} {v.shape}")

    b = int(cu_seqlens_q.numel() - 1)
    h = int(q.shape[1])
    d = int(q.shape[2])

    if softmax_scale is None:
        softmax_scale = 1.0 / math.sqrt(d)

    device = q.device
    dtype = q.dtype

    q_padded = torch.zeros((b, max_seqlen_q, h, d), device=device, dtype=dtype)
    k_padded = torch.zeros((b, max_seqlen_k, h, d), device=device, dtype=dtype)
    v_padded = torch.zeros((b, max_seqlen_k, h, d), device=device, dtype=dtype)
    q_lens = []
    k_lens = []
    for i in range(b):
        qs = int(cu_seqlens_q[i].item())
        qe = int(cu_seqlens_q[i + 1].item())
        ks = int(cu_seqlens_k[i].item())
        ke = int(cu_seqlens_k[i + 1].item())
        ql = qe - qs
        kl = ke - ks
        q_lens.append(ql)
        k_lens.append(kl)
        if ql:
            q_padded[i, :ql] = q[qs:qe]
        if kl:
            k_padded[i, :kl] = k[ks:ke]
            v_padded[i, :kl] = v[ks:ke]

    attn_mask = torch.zeros((b, 1, max_seqlen_q, max_seqlen_k), device=device, dtype=torch.float32)
    neg_inf = torch.finfo(attn_mask.dtype).min
    causal_mask = None
    if causal:
        causal_mask = torch.triu(
            torch.ones((max_seqlen_q, max_seqlen_k), device=device, dtype=torch.bool),
            diagonal=1,
        )
    for i in range(b):
        ql = q_lens[i]
        kl = k_lens[i]
        if kl < max_seqlen_k:
            attn_mask[i, 0, :, kl:] = neg_inf
        if ql < max_seqlen_q:
            attn_mask[i, 0, ql:, :] = neg_inf
        if causal_mask is not None:
            attn_mask[i, 0, causal_mask] = neg_inf

    q_bhsd = q_padded.permute(0, 2, 1, 3).contiguous()
    k_bhsd = k_padded.permute(0, 2, 1, 3).contiguous()
    v_bhsd = v_padded.permute(0, 2, 1, 3).contiguous()

    out = F.scaled_dot_product_attention(
        q_bhsd,
        k_bhsd,
        v_bhsd,
        attn_mask=attn_mask,
        dropout_p=float(dropout_p),
        is_causal=False,
        scale=float(softmax_scale),
    )
    out = out.permute(0, 2, 1, 3).contiguous()

    outs = []
    for i in range(b):
        ql = q_lens[i]
        if ql:
            outs.append(out[i, :ql])
    if outs:
        return torch.cat(outs, dim=0)
    return q.new_zeros((0, h, d))
