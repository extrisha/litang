#!/usr/bin/env python3
"""将飞书多维表格导出的「课评.csv」「食堂窗口.csv」清洗、验签、去重并聚合成理评静态 JSON。

用法示例:
  python tools/build_forum_json.py --course 课评.csv --canteen 食堂窗口.csv -o dist/forum.json
"""

from __future__ import annotations

import argparse
import csv
import hashlib
import hmac
import json
import math
import os
import re
from collections import Counter, defaultdict
from datetime import datetime
from pathlib import Path
from typing import Any

SIG_SALT = os.environ.get("FORUM_SIG_SALT", "usst_forum_sig_v2")
LEGACY_SIG_SALT = "usst_forum_sig_v1"
_HEX_RE = re.compile(r"^[0-9a-fA-F]+$")

COURSE_TAG_COLUMNS = ("期末给分", "作业量", "考试难度", "讲课水平", "考勤频率")
CANTEEN_TAG_COLUMNS = ("分量", "辣吗", "出餐速度")


def canonical_target_key(target_key: str) -> str:
    """规范化 targetKey：统一小写并折叠空白与常见分隔符，与客户端保持一致。"""
    trimmed = (target_key or "").strip().lower()
    if not trimmed:
        return ""
    return re.sub(r"[\s,，;；、_]+", "_", trimmed)


def verify_token(token: str, target_key: str) -> str | None:
    """校验校内校验码格式与签名。

    返回匿名指纹（用于同一人同对象去重），校验不通过返回 None。
    注：对于在表格里由管理员人工补录、未经过 App 的记录，可在「校内校验码」填 `admin`。
    """
    raw = (token or "").strip()
    if raw == "admin":
        return "admin"
    if "-" not in raw:
        return None
    fp, sig = raw.split("-", 1)
    if fp == "guest" or len(fp) != 10 or len(sig) != 8:
        return None
    if not _HEX_RE.match(fp) or not _HEX_RE.match(sig):
        return None
    fp_lower = fp.lower()
    sig_lower = sig.lower()
    canon_key = canonical_target_key(target_key)
    expected_v2 = hmac.new(
        SIG_SALT.encode("utf-8"),
        f"{fp_lower}|{canon_key}".encode("utf-8"),
        hashlib.sha256,
    ).hexdigest()[:8]
    if hmac.compare_digest(sig_lower, expected_v2):
        return fp_lower
    expected_v1 = hashlib.sha256(
        f"{fp}:{target_key}:{LEGACY_SIG_SALT}".encode("utf-8")
    ).hexdigest()[:8]
    if hmac.compare_digest(sig_lower, expected_v1.lower()):
        return fp_lower
    return None


def _extract_fp(raw_token: str, target_keys: list[str], row_idx: int) -> str | None:
    """校验并返回用于去重的指纹；admin 补录按行保留多条，不互相覆盖。"""
    for key in target_keys:
        fp = verify_token(raw_token, key)
        if fp == "admin":
            return f"admin_{row_idx}"
        if fp is not None:
            return fp
    return None


def _stable_review_id(
    prefix: str,
    subject_id: str,
    created_at: str,
    rating: float,
    body: str,
) -> str:
    """生成公开评价 ID：不掺入用户指纹 fp，杜绝从公开 forum.json 穷举反推学号。"""
    payload = f"{subject_id}|{created_at}|{rating:.1f}|{body}"
    digest = hashlib.sha256(payload.encode("utf-8")).hexdigest()[:8]
    return f"{prefix}_{digest}"


def _parse_created_at(row: dict[str, Any], fallback_iso: str) -> str:
    for col in ("创建时间", "提交时间", "createdAt", "更新时间"):
        val = (row.get(col) or "").strip()
        if not val:
            continue
        normalized = val.replace("/", "-")
        try:
            return datetime.fromisoformat(normalized).isoformat(timespec="seconds")
        except ValueError:
            pass
        for fmt in ("%Y-%m-%d %H:%M:%S", "%Y-%m-%d %H:%M", "%Y-%m-%d"):
            try:
                return datetime.strptime(normalized, fmt).isoformat(timespec="seconds")
            except ValueError:
                pass
    return fallback_iso


def _created_at_sort_key(iso_str: str) -> float:
    try:
        return datetime.fromisoformat(iso_str).timestamp()
    except ValueError:
        return 0.0


def parse_tags(raw: str) -> list[str]:
    if not raw:
        return []
    for sep in (",", "，", ";", "；", "\n"):
        raw = raw.replace(sep, ",")
    return [t.strip() for t in raw.split(",") if t.strip()]


def collect_dimension_tags(row: dict[str, Any], columns: tuple[str, ...]) -> list[str]:
    """从分项下拉列（及兼容的「标签」列）提取去重后的标签列表。"""
    seen: set[str] = set()
    tags: list[str] = []
    for col in (*columns, "标签"):
        for t in parse_tags(row.get(col) or ""):
            if t not in seen:
                seen.add(t)
                tags.append(t)
    return tags


def parse_price(raw: str) -> float | None:
    text = (raw or "").strip().lstrip("¥￥")
    if not text:
        return None
    try:
        val = float(text)
        return val if math.isfinite(val) and val > 0 else None
    except ValueError:
        return None


def format_avg_price(prices: list[float]) -> str:
    if not prices:
        return ""
    avg = round(sum(prices) / len(prices), 1)
    label = str(int(avg)) if avg.is_integer() else f"{avg:.1f}"
    return f"人均 ¥{label}"


def parse_rating(raw: str) -> float:
    try:
        val = float((raw or "").strip())
        if not math.isfinite(val) or val <= 0:
            return 0.0
        return max(1.0, min(5.0, val))
    except ValueError:
        return 0.0


def build_course_subjects(csv_path: Path) -> list[dict[str, Any]]:
    if not csv_path.exists():
        return []

    fallback_iso = datetime.now().isoformat(timespec="seconds")
    dedup: dict[tuple[str, str], dict[str, Any]] = {}
    with csv_path.open("r", encoding="utf-8-sig", newline="") as f:
        for idx, row in enumerate(csv.DictReader(f), start=1):
            if (row.get("审核状态") or "").strip() != "通过":
                continue
            title = (row.get("课程名称") or "").strip()
            teacher = (row.get("任课教师") or "").strip()
            course_code = (row.get("课程号") or "").strip()
            body = (row.get("具体评价") or "").strip()
            rating = parse_rating(row.get("评分") or "")
            if not title or not body or rating <= 0:
                continue

            subject_id = f"course_{course_code or title}_{teacher}".replace(" ", "_")
            candidate_keys = [
                f"course:{subject_id}",
                f"course:{f'course_{title}_{teacher}'.replace(' ', '_')}",
                f"course:course_{course_code}_" if course_code else "",
                f"course:course_{title}_",
                f"course:manual:{title.lower()}:{teacher.lower()}",
            ]
            candidate_keys = [k for k in candidate_keys if k]
            fp = _extract_fp(row.get("校内校验码") or "", candidate_keys, idx)
            if fp is None:
                continue

            created_at = _parse_created_at(row, fallback_iso)
            prev = dedup.get((fp, subject_id))
            if prev is None or _created_at_sort_key(created_at) >= _created_at_sort_key(
                prev["createdAt"]
            ):
                dedup[(fp, subject_id)] = {
                    "id": _stable_review_id("cr", subject_id, created_at, rating, body),
                    "subjectId": subject_id,
                    "title": title,
                    "teacher": teacher,
                    "courseCode": course_code,
                    "rating": rating,
                    "tags": collect_dimension_tags(row, COURSE_TAG_COLUMNS),
                    "body": body,
                    "term": (row.get("学期") or "").strip(),
                    "createdAt": created_at,
                }

    grouped: dict[str, list[dict[str, Any]]] = defaultdict(list)
    for item in dedup.values():
        grouped[item["subjectId"]].append(item)

    subjects: list[dict[str, Any]] = []
    for subject_id, items in grouped.items():
        items.sort(
            key=lambda it: (_created_at_sort_key(it["createdAt"]), it["id"]),
            reverse=True,
        )
        first = items[0]
        course_code = next((it["courseCode"] for it in items if it["courseCode"]), "")
        tag_counter: Counter[str] = Counter()
        for it in items:
            tag_counter.update(it["tags"])
        avg = round(sum(it["rating"] for it in items) / len(items), 1)
        subjects.append(
            {
                "id": subject_id,
                "category": "course",
                "title": first["title"],
                "subtitle": first["teacher"],
                "courseCode": course_code,
                "teacher": first["teacher"],
                "avgRating": avg,
                "reviewCount": len(items),
                "topTags": [t for t, _ in tag_counter.most_common(5)],
                "updatedAt": items[0]["createdAt"],
                "reviews": [
                    {
                        "id": it["id"],
                        "rating": it["rating"],
                        "tags": it["tags"],
                        "body": it["body"],
                        "term": it["term"],
                        "createdAt": it["createdAt"],
                    }
                    for it in items
                ],
            }
        )
    return subjects


def build_canteen_subjects(csv_path: Path) -> list[dict[str, Any]]:
    if not csv_path.exists():
        return []

    fallback_iso = datetime.now().isoformat(timespec="seconds")
    dedup: dict[tuple[str, str], dict[str, Any]] = {}
    with csv_path.open("r", encoding="utf-8-sig", newline="") as f:
        for idx, row in enumerate(csv.DictReader(f), start=1):
            if (row.get("审核状态") or "").strip() != "通过":
                continue
            title = (row.get("窗口名称") or "").strip()
            campus = (row.get("校区") or "").strip()
            canteen = (row.get("食堂") or "").strip()
            body = (row.get("具体评价") or "").strip()
            rating = parse_rating(row.get("评分") or "")
            if not title or not body or rating <= 0:
                continue

            subject_id = f"canteen_{canteen}_{title}".replace(" ", "_")
            candidate_keys = [
                f"canteen:{subject_id}",
                f"canteen:canteen__{title}" if canteen else "",
                f"canteen:manual:{title.lower()}:{canteen.lower()}",
            ]
            candidate_keys = [k for k in candidate_keys if k]
            fp = _extract_fp(row.get("校内校验码") or "", candidate_keys, idx)
            if fp is None:
                continue

            created_at = _parse_created_at(row, fallback_iso)
            prev = dedup.get((fp, subject_id))
            if prev is None or _created_at_sort_key(created_at) >= _created_at_sort_key(
                prev["createdAt"]
            ):
                dedup[(fp, subject_id)] = {
                    "id": _stable_review_id("ct", subject_id, created_at, rating, body),
                    "subjectId": subject_id,
                    "title": title,
                    "campus": campus,
                    "canteenName": canteen,
                    "price": parse_price(row.get("价格") or ""),
                    "rating": rating,
                    "tags": collect_dimension_tags(row, CANTEEN_TAG_COLUMNS),
                    "body": body,
                    "createdAt": created_at,
                }

    grouped: dict[str, list[dict[str, Any]]] = defaultdict(list)
    for item in dedup.values():
        grouped[item["subjectId"]].append(item)

    subjects: list[dict[str, Any]] = []
    for subject_id, items in grouped.items():
        items.sort(
            key=lambda it: (_created_at_sort_key(it["createdAt"]), it["id"]),
            reverse=True,
        )
        first = items[0]
        tag_counter: Counter[str] = Counter()
        for it in items:
            tag_counter.update(it["tags"])
        avg = round(sum(it["rating"] for it in items) / len(items), 1)
        subtitle = " · ".join(
            p for p in (first["campus"], first["canteenName"]) if p
        )
        prices = [it["price"] for it in items if it.get("price") is not None]
        subjects.append(
            {
                "id": subject_id,
                "category": "canteen",
                "title": first["title"],
                "subtitle": subtitle,
                "campus": first["campus"],
                "canteenName": first["canteenName"],
                "meta": format_avg_price(prices),
                "avgRating": avg,
                "reviewCount": len(items),
                "topTags": [t for t, _ in tag_counter.most_common(5)],
                "updatedAt": items[0]["createdAt"],
                "reviews": [
                    {
                        "id": it["id"],
                        "rating": it["rating"],
                        "tags": it["tags"],
                        "body": it["body"],
                        "term": "",
                        "createdAt": it["createdAt"],
                    }
                    for it in items
                ],
            }
        )
    return subjects


def main() -> None:
    parser = argparse.ArgumentParser(description="生成理评静态评价库 JSON")
    parser.add_argument("--course", type=Path, help="飞书导出的课评 CSV 路径")
    parser.add_argument("--canteen", type=Path, help="飞书导出的食堂窗口 CSV 路径")
    parser.add_argument(
        "-o", "--output", type=Path, default=Path("forum_static.json"), help="输出 JSON 路径"
    )
    args = parser.parse_args()

    items: list[dict[str, Any]] = []
    if args.course:
        items.extend(build_course_subjects(args.course))
    if args.canteen:
        items.extend(build_canteen_subjects(args.canteen))

    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(
        json.dumps({"items": items}, ensure_ascii=False, indent=2),
        encoding="utf-8",
    )
    print(f"已生成 {len(items)} 条聚合评价对象 -> {args.output}")


if __name__ == "__main__":
    main()
