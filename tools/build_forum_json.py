#!/usr/bin/env python3
"""将飞书多维表格导出的「课评.csv」「食堂窗口.csv」清洗、验签、去重并聚合成理评静态 JSON。

用法示例:
  python tools/build_forum_json.py --course 课评.csv --canteen 食堂窗口.csv -o dist/forum.json
"""

from __future__ import annotations

import argparse
import csv
import hashlib
import json
import re
from collections import Counter, defaultdict
from datetime import datetime
from pathlib import Path
from typing import Any

SIG_SALT = "usst_forum_sig_v1"
_HEX_RE = re.compile(r"^[0-9a-fA-F]+$")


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
    expected = hashlib.sha256(f"{fp}:{target_key}:{SIG_SALT}".encode("utf-8")).hexdigest()[:8]
    if sig != expected:
        return None
    return fp


def _extract_fp(raw_token: str, target_keys: list[str], row_idx: int) -> str | None:
    """校验并返回用于去重的指纹；admin 补录按行保留多条，不互相覆盖。"""
    for key in target_keys:
        fp = verify_token(raw_token, key)
        if fp == "admin":
            return f"admin_{row_idx}"
        if fp is not None:
            return fp
    return None


def _stable_review_id(prefix: str, fp: str, subject_id: str, body: str) -> str:
    digest = hashlib.sha256(f"{fp}|{subject_id}|{body}".encode("utf-8")).hexdigest()[:8]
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
    return fallback_iso


def parse_tags(raw: str) -> list[str]:
    if not raw:
        return []
    for sep in (",", "，", ";", "；", "\n"):
        raw = raw.replace(sep, ",")
    return [t.strip() for t in raw.split(",") if t.strip()]


def parse_rating(raw: str) -> float:
    try:
        val = float((raw or "").strip())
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
                f"course:manual:{title.lower()}:{teacher.lower()}",
            ]
            fp = _extract_fp(row.get("校内校验码") or "", candidate_keys, idx)
            if fp is None:
                continue

            dedup[(fp, subject_id)] = {
                "id": _stable_review_id("cr", fp, subject_id, body),
                "subjectId": subject_id,
                "title": title,
                "teacher": teacher,
                "courseCode": course_code,
                "rating": rating,
                "tags": parse_tags(row.get("标签") or ""),
                "body": body,
                "term": (row.get("学期") or "").strip(),
                "createdAt": _parse_created_at(row, fallback_iso),
            }

    grouped: dict[str, list[dict[str, Any]]] = defaultdict(list)
    for item in dedup.values():
        grouped[item["subjectId"]].append(item)

    subjects: list[dict[str, Any]] = []
    for subject_id, items in grouped.items():
        first = items[0]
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
                "courseCode": first["courseCode"],
                "teacher": first["teacher"],
                "avgRating": avg,
                "reviewCount": len(items),
                "topTags": [t for t, _ in tag_counter.most_common(4)],
                "updatedAt": max(it["createdAt"] for it in items),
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
                f"canteen:manual:{title.lower()}:{canteen.lower()}",
            ]
            fp = _extract_fp(row.get("校内校验码") or "", candidate_keys, idx)
            if fp is None:
                continue

            dedup[(fp, subject_id)] = {
                "id": _stable_review_id("ct", fp, subject_id, body),
                "subjectId": subject_id,
                "title": title,
                "campus": campus,
                "canteenName": canteen,
                "rating": rating,
                "tags": parse_tags(row.get("标签") or ""),
                "body": body,
                "createdAt": _parse_created_at(row, fallback_iso),
            }

    grouped: dict[str, list[dict[str, Any]]] = defaultdict(list)
    for item in dedup.values():
        grouped[item["subjectId"]].append(item)

    subjects: list[dict[str, Any]] = []
    for subject_id, items in grouped.items():
        first = items[0]
        tag_counter: Counter[str] = Counter()
        for it in items:
            tag_counter.update(it["tags"])
        avg = round(sum(it["rating"] for it in items) / len(items), 1)
        subtitle = " · ".join(
            p for p in (first["campus"], first["canteenName"]) if p
        )
        subjects.append(
            {
                "id": subject_id,
                "category": "canteen",
                "title": first["title"],
                "subtitle": subtitle,
                "campus": first["campus"],
                "canteenName": first["canteenName"],
                "avgRating": avg,
                "reviewCount": len(items),
                "topTags": [t for t, _ in tag_counter.most_common(4)],
                "updatedAt": max(it["createdAt"] for it in items),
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
