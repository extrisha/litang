use lopdf::{Dictionary, Document, Object, ObjectId};
use serde::{Deserialize, Serialize};
use std::alloc::{alloc, dealloc, Layout};
use std::collections::{HashMap, HashSet};
use std::ffi::{CStr, CString};
use std::fs;
use std::os::raw::c_char;
use std::panic::{catch_unwind, AssertUnwindSafe};
use std::path::{Path, PathBuf};

const MAX_RECURSION_DEPTH: usize = 64;
const MAX_CLONE_DEPTH: usize = 128;

#[derive(Debug, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct OutlineEntry {
    pub title: String,
    pub page: u32,
    pub level: u32,
}

#[derive(Debug, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct InspectResponse {
    pub page_count: u32,
    pub outlines: Vec<OutlineEntry>,
}

#[derive(Debug, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct PageHeading {
    pub page: u32,
    pub lines: Vec<String>,
}

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ExtractInput {
    pub path: String,
    pub ranges: Vec<[u32; 2]>,
}

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ExtractRequest {
    pub inputs: Vec<ExtractInput>,
    pub output_path: String,
}

#[derive(Debug, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct ExtractResponse {
    pub output_path: String,
    pub page_count: u32,
}

#[derive(Debug, Serialize)]
struct FfiEnvelope<T> {
    ok: bool,
    #[serde(skip_serializing_if = "Option::is_none")]
    data: Option<T>,
    #[serde(skip_serializing_if = "Option::is_none")]
    error: Option<String>,
}

fn ok_json<T: Serialize>(data: T) -> *mut c_char {
    let payload = serde_json::to_string(&FfiEnvelope {
        ok: true,
        data: Some(data),
        error: None,
    })
    .unwrap_or_else(|e| format!(r#"{{"ok":false,"error":"序列化失败：{e}"}}"#));
    into_c_string(payload)
}

fn err_json(msg: impl Into<String>) -> *mut c_char {
    let payload = serde_json::to_string(&FfiEnvelope::<()> {
        ok: false,
        data: None,
        error: Some(msg.into()),
    })
    .unwrap_or_else(|_| r#"{"ok":false,"error":"未知错误"}"#.to_string());
    into_c_string(payload)
}

fn into_c_string(s: String) -> *mut c_char {
    let sanitized = s.replace('\0', "");
    CString::new(sanitized)
        .unwrap_or_else(|_| CString::new(r#"{"ok":false,"error":"CString 编码失败"}"#).unwrap())
        .into_raw()
}

unsafe fn read_c_str(ptr: *const c_char) -> Result<String, String> {
    if ptr.is_null() {
        return Err("参数指针为空".to_string());
    }
    CStr::from_ptr(ptr)
        .to_str()
        .map(|s| s.to_owned())
        .map_err(|e| format!("UTF-8 解码失败：{e}"))
}

#[no_mangle]
pub extern "C" fn litang_pdf_alloc(size: usize) -> *mut u8 {
    let alloc_size = size.max(1);
    let Ok(layout) = Layout::from_size_align(alloc_size, 1) else {
        return std::ptr::null_mut();
    };
    unsafe { alloc(layout) }
}

#[no_mangle]
pub extern "C" fn litang_pdf_free(ptr: *mut u8, size: usize) {
    if ptr.is_null() {
        return;
    }
    let alloc_size = size.max(1);
    if let Ok(layout) = Layout::from_size_align(alloc_size, 1) {
        unsafe { dealloc(ptr, layout) };
    }
}

#[no_mangle]
pub extern "C" fn litang_pdf_free_string(ptr: *mut c_char) {
    if ptr.is_null() {
        return;
    }
    unsafe {
        drop(CString::from_raw(ptr));
    }
}

#[no_mangle]
pub extern "C" fn litang_pdf_inspect(path_utf8: *const c_char) -> *mut c_char {
    match catch_unwind(|| {
        let path = unsafe { read_c_str(path_utf8) }?;
        if path.is_empty() {
            return Err("缺少 path".to_string());
        }
        inspect_pdf(Path::new(&path))
    }) {
        Ok(Ok(res)) => ok_json(res),
        Ok(Err(e)) => err_json(e),
        Err(_) => err_json("PDF 结构解析发生内部异常"),
    }
}

#[no_mangle]
pub extern "C" fn litang_pdf_scan_headings(path_utf8: *const c_char) -> *mut c_char {
    match catch_unwind(|| {
        let path = unsafe { read_c_str(path_utf8) }?;
        if path.is_empty() {
            return Err("缺少 path".to_string());
        }
        scan_page_headings(Path::new(&path))
    }) {
        Ok(Ok(res)) => ok_json(res),
        Ok(Err(e)) => err_json(e),
        Err(_) => err_json("PDF 文本扫描发生内部异常"),
    }
}

#[no_mangle]
pub extern "C" fn litang_pdf_extract_pages(request_json_utf8: *const c_char) -> *mut c_char {
    match catch_unwind(|| {
        let raw = unsafe { read_c_str(request_json_utf8) }?;
        let req: ExtractRequest =
            serde_json::from_str(&raw).map_err(|e| format!("参数 JSON 解析失败：{e}"))?;
        extract_pages(&req)
    }) {
        Ok(Ok(res)) => ok_json(res),
        Ok(Err(e)) => err_json(e),
        Err(_) => err_json("PDF 裁切导出发生内部异常"),
    }
}

fn decode_pdf_text(bytes: &[u8]) -> String {
    if bytes.len() >= 2 && bytes[0] == 0xFE && bytes[1] == 0xFF {
        let units: Vec<u16> = bytes[2..]
            .chunks_exact(2)
            .map(|c| u16::from_be_bytes([c[0], c[1]]))
            .collect();
        return String::from_utf16_lossy(&units).trim().to_string();
    }
    if bytes.len() >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE {
        let units: Vec<u16> = bytes[2..]
            .chunks_exact(2)
            .map(|c| u16::from_le_bytes([c[0], c[1]]))
            .collect();
        return String::from_utf16_lossy(&units).trim().to_string();
    }
    if let Ok(s) = std::str::from_utf8(bytes) {
        return s.trim().to_string();
    }
    bytes.iter().map(|&b| b as char).collect::<String>().trim().to_string()
}

fn deref<'a>(doc: &'a Document, obj: &'a Object) -> Option<&'a Object> {
    let mut cur = obj;
    for _ in 0..16 {
        match cur {
            Object::Reference(id) => cur = doc.get_object(*id).ok()?,
            _ => return Some(cur),
        }
    }
    None
}

fn collect_named_dests(doc: &Document) -> HashMap<Vec<u8>, ObjectId> {
    let mut map = HashMap::new();
    let Ok(catalog) = doc.catalog() else {
        return map;
    };
    if let Ok(dests_obj) = catalog.get(b"Dests") {
        if let Some(Object::Dictionary(dict)) = deref(doc, dests_obj) {
            for (k, v) in dict.iter() {
                if let Some(page_id) = resolve_dest_array_page(doc, v) {
                    map.insert(k.clone(), page_id);
                }
            }
        }
    }
    if let Ok(names_obj) = catalog.get(b"Names") {
        if let Some(Object::Dictionary(names_dict)) = deref(doc, names_obj) {
            if let Ok(dests_tree) = names_dict.get(b"Dests") {
                let mut visited = HashSet::new();
                collect_name_tree(doc, dests_tree, 0, &mut visited, &mut map);
            }
        }
    }
    map
}

fn collect_name_tree(
    doc: &Document,
    node_obj: &Object,
    depth: usize,
    visited: &mut HashSet<ObjectId>,
    out: &mut HashMap<Vec<u8>, ObjectId>,
) {
    if depth >= MAX_RECURSION_DEPTH {
        return;
    }
    if let Object::Reference(id) = node_obj {
        if !visited.insert(*id) {
            return;
        }
    }
    let Some(Object::Dictionary(dict)) = deref(doc, node_obj) else {
        return;
    };
    if let Some(Object::Array(arr)) = dict.get(b"Names").ok().and_then(|o| deref(doc, o)) {
        for pair in arr.chunks_exact(2) {
            let key = match deref(doc, &pair[0]) {
                Some(Object::String(b, _)) | Some(Object::Name(b)) => b.clone(),
                _ => continue,
            };
            if let Some(page_id) = resolve_dest_array_page(doc, &pair[1]) {
                out.insert(key, page_id);
            }
        }
    }
    if let Some(Object::Array(kids)) = dict.get(b"Kids").ok().and_then(|o| deref(doc, o)) {
        for kid in kids {
            collect_name_tree(doc, kid, depth + 1, visited, out);
        }
    }
}

fn resolve_dest_array_page(doc: &Document, dest_obj: &Object) -> Option<ObjectId> {
    let mut visited = HashSet::new();
    resolve_dest_array_page_inner(doc, dest_obj, 0, &mut visited)
}

fn resolve_dest_array_page_inner(
    doc: &Document,
    dest_obj: &Object,
    depth: usize,
    visited: &mut HashSet<ObjectId>,
) -> Option<ObjectId> {
    if depth >= MAX_RECURSION_DEPTH {
        return None;
    }
    if let Object::Reference(id) = dest_obj {
        if !visited.insert(*id) {
            return None;
        }
    }
    let resolved = deref(doc, dest_obj)?;
    match resolved {
        Object::Array(arr) => match arr.first()? {
            Object::Reference(id) => Some(*id),
            _ => None,
        },
        Object::Dictionary(dict) => {
            let d = dict.get(b"D").ok()?;
            resolve_dest_array_page_inner(doc, d, depth + 1, visited)
        }
        _ => None,
    }
}

fn resolve_outline_page(
    doc: &Document,
    item: &Dictionary,
    page_map: &HashMap<ObjectId, u32>,
    named_dests: &HashMap<Vec<u8>, ObjectId>,
) -> Option<u32> {
    let dest_obj = if let Ok(dest) = item.get(b"Dest") {
        Some(dest)
    } else if let Ok(action) = item.get(b"A") {
        if let Some(Object::Dictionary(action_dict)) = deref(doc, action) {
            action_dict.get(b"D").ok()
        } else {
            None
        }
    } else {
        None
    }?;

    let target_id = match deref(doc, dest_obj)? {
        Object::Array(arr) => match arr.first()? {
            Object::Reference(id) => *id,
            _ => return None,
        },
        Object::String(key, _) | Object::Name(key) => *named_dests.get(key)?,
        _ => return None,
    };

    page_map.get(&target_id).copied()
}

fn collect_outlines(
    doc: &Document,
    first: Option<ObjectId>,
    level: u32,
    page_map: &HashMap<ObjectId, u32>,
    named_dests: &HashMap<Vec<u8>, ObjectId>,
    visited: &mut HashSet<ObjectId>,
    out: &mut Vec<OutlineEntry>,
) {
    if level >= MAX_RECURSION_DEPTH as u32 {
        return;
    }
    let mut current = first;
    while let Some(node_id) = current {
        if !visited.insert(node_id) {
            break;
        }
        let Ok(Object::Dictionary(dict)) = doc.get_object(node_id) else {
            break;
        };
        let title = dict
            .get(b"Title")
            .ok()
            .and_then(|o| deref(doc, o))
            .and_then(|o| match o {
                Object::String(bytes, _) => Some(decode_pdf_text(bytes)),
                Object::Name(bytes) => Some(decode_pdf_text(bytes)),
                _ => None,
            })
            .unwrap_or_default();

        if !title.is_empty() {
            if let Some(page) = resolve_outline_page(doc, dict, page_map, named_dests) {
                out.push(OutlineEntry { title, page, level });
            }
        }

        if let Ok(Object::Reference(child_id)) = dict.get(b"First") {
            collect_outlines(
                doc,
                Some(*child_id),
                level + 1,
                page_map,
                named_dests,
                visited,
                out,
            );
        }

        current = match dict.get(b"Next") {
            Ok(Object::Reference(next_id)) => Some(*next_id),
            _ => None,
        };
    }
}

fn load_pdf(path: &Path) -> Result<Document, String> {
    let mut doc = Document::load(path).map_err(|e| format!("PDF 打开失败：{e}"))?;
    if doc.is_encrypted() {
        doc.decrypt("")
            .map_err(|e| format!("PDF 已加密且无法自动解密：{e}"))?;
    }
    Ok(doc)
}

pub fn inspect_pdf(path: &Path) -> Result<InspectResponse, String> {
    let doc = load_pdf(path)?;
    let pages = doc.get_pages();
    let page_count = pages.len() as u32;
    let page_map: HashMap<ObjectId, u32> = pages.into_iter().map(|(num, id)| (id, num)).collect();
    let named_dests = collect_named_dests(&doc);

    let mut outlines = Vec::new();
    if let Ok(catalog) = doc.catalog() {
        if let Ok(outlines_obj) = catalog.get(b"Outlines") {
            if let Some(Object::Dictionary(root_dict)) = deref(&doc, outlines_obj) {
                if let Ok(Object::Reference(first_id)) = root_dict.get(b"First") {
                    let mut visited = HashSet::new();
                    collect_outlines(
                        &doc,
                        Some(*first_id),
                        0,
                        &page_map,
                        &named_dests,
                        &mut visited,
                        &mut outlines,
                    );
                }
            }
        }
    }

    Ok(InspectResponse {
        page_count,
        outlines,
    })
}

pub fn scan_page_headings(path: &Path) -> Result<Vec<PageHeading>, String> {
    let doc = load_pdf(path)?;
    let pages = doc.get_pages();
    let mut headings = Vec::with_capacity(pages.len());
    for page in pages.keys().copied() {
        let extracted = catch_unwind(AssertUnwindSafe(|| doc.extract_text(&[page])));
        if let Ok(Ok(raw)) = extracted {
            let lines: Vec<String> = raw
                .lines()
                .map(|l| l.trim())
                .filter(|l| !l.is_empty())
                .take(8)
                .map(|l| l.to_string())
                .collect();
            if !lines.is_empty() {
                headings.push(PageHeading { page, lines });
            }
        }
    }
    Ok(headings)
}

fn is_forbidden_page_graph_object(obj: &Object) -> bool {
    let Object::Dictionary(dict) = obj else {
        return false;
    };
    matches!(
        dict.get(b"Type").ok(),
        Some(Object::Name(name))
            if name == b"Page" || name == b"Pages" || name == b"Catalog"
    )
}

fn clone_object_deep(
    src: &Document,
    dst: &mut Document,
    obj: &Object,
    remap: &mut HashMap<ObjectId, ObjectId>,
    depth: usize,
) -> Object {
    if depth >= MAX_CLONE_DEPTH {
        return Object::Null;
    }
    match obj {
        Object::Reference(old_id) => {
            if let Some(&new_id) = remap.get(old_id) {
                return Object::Reference(new_id);
            }
            if let Ok(target) = src.get_object(*old_id) {
                if is_forbidden_page_graph_object(target) {
                    return Object::Null;
                }
                let new_id = dst.new_object_id();
                remap.insert(*old_id, new_id);
                let cloned = clone_object_deep(src, dst, target, remap, depth + 1);
                dst.objects.insert(new_id, cloned);
                Object::Reference(new_id)
            } else {
                let new_id = dst.new_object_id();
                remap.insert(*old_id, new_id);
                dst.objects.insert(new_id, Object::Null);
                Object::Reference(new_id)
            }
        }
        Object::Array(items) => Object::Array(
            items
                .iter()
                .map(|item| clone_object_deep(src, dst, item, remap, depth + 1))
                .collect(),
        ),
        Object::Dictionary(dict) => {
            let mut new_dict = Dictionary::new();
            for (k, v) in dict.iter() {
                new_dict.set(k.clone(), clone_object_deep(src, dst, v, remap, depth + 1));
            }
            Object::Dictionary(new_dict)
        }
        Object::Stream(stream) => {
            let mut new_dict = Dictionary::new();
            for (k, v) in stream.dict.iter() {
                new_dict.set(k.clone(), clone_object_deep(src, dst, v, remap, depth + 1));
            }
            Object::Stream(lopdf::Stream::new(new_dict, stream.content.clone()))
        }
        other => other.clone(),
    }
}

fn collect_inherited_page_attrs(src: &Document, page_id: ObjectId) -> Dictionary {
    let mut merged = Dictionary::new();
    let mut chain = Vec::new();
    let mut cur = Some(page_id);
    let mut visited = HashSet::new();
    while let Some(id) = cur {
        if !visited.insert(id) {
            break;
        }
        let Ok(Object::Dictionary(dict)) = src.get_object(id) else {
            break;
        };
        chain.push(dict);
        cur = match dict.get(b"Parent") {
            Ok(Object::Reference(parent_id)) => Some(*parent_id),
            _ => None,
        };
    }
    // 从祖先到当前页覆盖：保证 MediaBox / CropBox / Resources / Rotate 不会丢失。
    for dict in chain.into_iter().rev() {
        for key in [
            b"Resources".as_slice(),
            b"MediaBox".as_slice(),
            b"CropBox".as_slice(),
            b"Rotate".as_slice(),
        ] {
            if let Ok(val) = dict.get(key) {
                merged.set(key.to_vec(), val.clone());
            }
        }
    }
    merged
}

fn copy_page_into(
    src: &Document,
    dst: &mut Document,
    page_id: ObjectId,
    dst_pages_id: ObjectId,
    remap: &mut HashMap<ObjectId, ObjectId>,
) -> Result<ObjectId, String> {
    let Ok(Object::Dictionary(src_page_dict)) = src.get_object(page_id) else {
        return Err("源页面对象无效".to_string());
    };
    let inherited = collect_inherited_page_attrs(src, page_id);
    let mut new_page_dict = Dictionary::new();
    for (k, v) in src_page_dict.iter() {
        if matches!(
            k.as_slice(),
            b"Parent" | b"Annots" | b"StructParents" | b"B" | b"Tabs" | b"Thumb"
        ) {
            continue;
        }
        new_page_dict.set(k.clone(), clone_object_deep(src, dst, v, remap, 0));
    }
    for (k, v) in inherited.iter() {
        if !new_page_dict.has(k) {
            new_page_dict.set(k.clone(), clone_object_deep(src, dst, v, remap, 0));
        }
    }
    new_page_dict.set(b"Type".to_vec(), Object::Name(b"Page".to_vec()));
    new_page_dict.set(b"Parent".to_vec(), Object::Reference(dst_pages_id));

    let new_page_id = dst.add_object(Object::Dictionary(new_page_dict));
    Ok(new_page_id)
}

struct PartFileGuard {
    path: PathBuf,
    armed: bool,
}

impl PartFileGuard {
    fn new(path: PathBuf) -> Self {
        Self { path, armed: true }
    }

    fn disarm(&mut self) {
        self.armed = false;
    }
}

impl Drop for PartFileGuard {
    fn drop(&mut self) {
        if self.armed && self.path.exists() {
            let _ = fs::remove_file(&self.path);
        }
    }
}

pub fn extract_pages(req: &ExtractRequest) -> Result<ExtractResponse, String> {
    if req.inputs.is_empty() || req.output_path.is_empty() {
        return Err("缺少 inputs 或 outputPath".to_string());
    }
    let out_path = PathBuf::from(&req.output_path);
    if let Some(parent) = out_path.parent() {
        if !parent.as_os_str().is_empty() {
            fs::create_dir_all(parent).map_err(|e| format!("创建输出目录失败：{e}"))?;
        }
    }
    let part_path = PathBuf::from(format!("{}.part", req.output_path));
    if part_path.exists() {
        let _ = fs::remove_file(&part_path);
    }
    let mut part_guard = PartFileGuard::new(part_path.clone());

    let mut out_doc = Document::with_version("1.5");
    let pages_id = out_doc.new_object_id();
    let mut kids: Vec<Object> = Vec::new();

    for input in &req.inputs {
        if input.path.is_empty() || input.ranges.is_empty() {
            continue;
        }
        let src_doc = load_pdf(Path::new(&input.path))?;
        let pages = src_doc.get_pages();
        let total = pages.len() as u32;
        if total == 0 {
            continue;
        }
        let mut remap = HashMap::new();
        for range in &input.ranges {
            let raw_start = range[0];
            let raw_end = range[1];
            if raw_start > raw_end || raw_end == 0 || raw_start > total {
                continue;
            }
            let start = raw_start.max(1);
            let end = raw_end.min(total);
            for page_num in start..=end {
                if let Some(&src_page_id) = pages.get(&page_num) {
                    let new_page_id =
                        copy_page_into(&src_doc, &mut out_doc, src_page_id, pages_id, &mut remap)?;
                    kids.push(Object::Reference(new_page_id));
                }
            }
        }
    }

    if kids.is_empty() {
        return Err("未导出任何页面".to_string());
    }

    let mut pages_dict = Dictionary::new();
    pages_dict.set(b"Type".to_vec(), Object::Name(b"Pages".to_vec()));
    pages_dict.set(b"Count".to_vec(), Object::Integer(kids.len() as i64));
    pages_dict.set(b"Kids".to_vec(), Object::Array(kids));
    out_doc.objects.insert(pages_id, Object::Dictionary(pages_dict));

    let mut catalog = Dictionary::new();
    catalog.set(b"Type".to_vec(), Object::Name(b"Catalog".to_vec()));
    catalog.set(b"Pages".to_vec(), Object::Reference(pages_id));
    let catalog_id = out_doc.add_object(Object::Dictionary(catalog));
    out_doc.trailer.set(b"Root".to_vec(), Object::Reference(catalog_id));

    out_doc
        .save(&part_path)
        .map_err(|e| format!("PDF 保存失败：{e}"))?;

    let verify_doc = load_pdf(&part_path).map_err(|e| format!("导出 PDF 校验失败：{e}"))?;
    let written_pages = verify_doc.get_pages().len() as u32;
    if written_pages == 0 {
        return Err("导出 PDF 校验失败：页面数为 0".to_string());
    }

    let backup_path = PathBuf::from(format!("{}.bak", req.output_path));
    if backup_path.exists() {
        let _ = fs::remove_file(&backup_path);
    }
    let had_existing = out_path.exists();
    if had_existing {
        fs::rename(&out_path, &backup_path)
            .map_err(|e| format!("备份原输出文件失败：{e}"))?;
    }
    if let Err(rename_err) = fs::rename(&part_path, &out_path) {
        if let Err(copy_err) = fs::copy(&part_path, &out_path) {
            if had_existing && backup_path.exists() {
                let _ = fs::rename(&backup_path, &out_path);
            }
            return Err(format!("写入目标文件失败：{rename_err}; {copy_err}"));
        }
        let _ = fs::remove_file(&part_path);
    }
    part_guard.disarm();
    if had_existing && backup_path.exists() {
        let _ = fs::remove_file(&backup_path);
    }

    Ok(ExtractResponse {
        output_path: req.output_path.clone(),
        page_count: written_pages,
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use lopdf::content::{Content, Operation};
    use lopdf::{dictionary, Stream};
    use std::time::{SystemTime, UNIX_EPOCH};

    fn encode_utf16be_with_bom(s: &str) -> Vec<u8> {
        let mut out = vec![0xFE, 0xFF];
        for unit in s.encode_utf16() {
            out.extend_from_slice(&unit.to_be_bytes());
        }
        out
    }

    fn temp_dir(name: &str) -> PathBuf {
        let nanos = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        let pid = std::process::id();
        let dir = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
            .join("target")
            .join("test_tmp")
            .join(format!("litang_pdf_trim_{name}_{pid}_{nanos}"));
        fs::create_dir_all(&dir).unwrap();
        dir
    }

    fn build_sample_pdf(path: &Path, page_texts: &[&str], outlines: &[(&str, usize, u32)]) {
        let mut doc = Document::with_version("1.5");
        let pages_id = doc.new_object_id();

        let font_id = doc.add_object(dictionary! {
            "Type" => "Font",
            "Subtype" => "Type1",
            "BaseFont" => "Helvetica",
        });
        let resources_id = doc.add_object(dictionary! {
            "Font" => dictionary! {
                "F1" => font_id,
            },
        });

        let mut page_ids = Vec::new();
        for text in page_texts {
            let content = Content {
                operations: vec![
                    Operation::new("BT", vec![]),
                    Operation::new("Tf", vec!["F1".into(), 12.into()]),
                    Operation::new("Td", vec![50.into(), 750.into()]),
                    Operation::new("Tj", vec![Object::string_literal(*text)]),
                    Operation::new("ET", vec![]),
                ],
            };
            let content_id = doc.add_object(Stream::new(dictionary! {}, content.encode().unwrap()));
            let page_id = doc.add_object(dictionary! {
                "Type" => "Page",
                "Parent" => pages_id,
                "Contents" => content_id,
            });
            page_ids.push(page_id);
        }

        // 将 MediaBox 和 Resources 放在父节点 Pages 上，验证继承属性提取。
        let pages_dict = dictionary! {
            "Type" => "Pages",
            "Kids" => page_ids.iter().map(|&id| Object::Reference(id)).collect::<Vec<_>>(),
            "Count" => page_ids.len() as i64,
            "MediaBox" => vec![0.into(), 0.into(), 595.into(), 842.into()],
            "Resources" => resources_id,
        };
        doc.objects.insert(pages_id, Object::Dictionary(pages_dict));

        let mut catalog = dictionary! {
            "Type" => "Catalog",
            "Pages" => pages_id,
        };

        if !outlines.is_empty() {
            let outlines_root_id = doc.new_object_id();
            let mut item_ids = Vec::new();
            for _ in outlines {
                item_ids.push(doc.new_object_id());
            }
            for (idx, (title, page_idx, _level)) in outlines.iter().enumerate() {
                let mut item = dictionary! {
                    "Title" => Object::String(encode_utf16be_with_bom(title), lopdf::StringFormat::Literal),
                    "Parent" => outlines_root_id,
                    "Dest" => vec![Object::Reference(page_ids[*page_idx]), Object::Name(b"Fit".to_vec())],
                };
                if idx > 0 {
                    item.set("Prev", item_ids[idx - 1]);
                }
                if idx + 1 < item_ids.len() {
                    item.set("Next", item_ids[idx + 1]);
                }
                doc.objects.insert(item_ids[idx], Object::Dictionary(item));
            }
            doc.objects.insert(
                outlines_root_id,
                Object::Dictionary(dictionary! {
                    "Type" => "Outlines",
                    "First" => item_ids[0],
                    "Last" => *item_ids.last().unwrap(),
                    "Count" => item_ids.len() as i64,
                }),
            );
            catalog.set("Outlines", outlines_root_id);
        }

        let catalog_id = doc.add_object(catalog);
        doc.trailer.set("Root", catalog_id);
        doc.save(path).unwrap();
    }

    #[test]
    fn inspect_and_scan_and_extract_work_end_to_end() {
        let dir = temp_dir("e2e");
        let pdf1 = dir.join("a.pdf");
        let pdf2 = dir.join("b.pdf");
        let out_pdf = dir.join("nested").join("trimmed.pdf");

        build_sample_pdf(
            &pdf1,
            &["Major A Page 1", "Major B Page 2", "Major B Page 3"],
            &[("计算机科学与技术(080901)", 0, 0), ("软件工程(080902)", 1, 0)],
        );
        build_sample_pdf(&pdf2, &["Appendix Page 1"], &[]);

        let inspected = inspect_pdf(&pdf1).unwrap();
        assert_eq!(inspected.page_count, 3);
        assert_eq!(
            inspected.outlines,
            vec![
                OutlineEntry {
                    title: "计算机科学与技术(080901)".to_string(),
                    page: 1,
                    level: 0,
                },
                OutlineEntry {
                    title: "软件工程(080902)".to_string(),
                    page: 2,
                    level: 0,
                },
            ]
        );

        let headings = scan_page_headings(&pdf1).unwrap();
        assert_eq!(headings.len(), 3);
        assert_eq!(headings[0].lines, vec!["Major A Page 1"]);
        assert_eq!(headings[1].lines, vec!["Major B Page 2"]);

        let extracted = extract_pages(&ExtractRequest {
            inputs: vec![
                ExtractInput {
                    path: pdf1.to_string_lossy().into_owned(),
                    ranges: vec![[2, 99]], // 验证超出总页数时的 clamp 行为
                },
                ExtractInput {
                    path: pdf2.to_string_lossy().into_owned(),
                    ranges: vec![[1, 1]],
                },
            ],
            output_path: out_pdf.to_string_lossy().into_owned(),
        })
        .unwrap();

        assert_eq!(extracted.page_count, 3);
        let out_headings = scan_page_headings(&out_pdf).unwrap();
        assert_eq!(
            out_headings,
            vec![
                PageHeading {
                    page: 1,
                    lines: vec!["Major B Page 2".to_string()],
                },
                PageHeading {
                    page: 2,
                    lines: vec!["Major B Page 3".to_string()],
                },
                PageHeading {
                    page: 3,
                    lines: vec!["Appendix Page 1".to_string()],
                },
            ]
        );

        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn extract_pages_ignores_cross_page_annots_and_page_graph_leaks() {
        let dir = temp_dir("cross_annot");
        let src_pdf = dir.join("multi.pdf");
        let out_pdf = dir.join("single.pdf");

        let mut doc = Document::with_version("1.5");
        let pages_id = doc.new_object_id();
        let font_id = doc.add_object(dictionary! {
            "Type" => "Font",
            "Subtype" => "Type1",
            "BaseFont" => "Helvetica",
        });
        let resources_id = doc.add_object(dictionary! {
            "Font" => dictionary! { "F1" => font_id },
        });
        let mut page_ids = Vec::new();
        for text in ["Page 1", "Page 2", "Page 3"] {
            let content = Content {
                operations: vec![
                    Operation::new("BT", vec![]),
                    Operation::new("Tf", vec!["F1".into(), 12.into()]),
                    Operation::new("Td", vec![50.into(), 750.into()]),
                    Operation::new("Tj", vec![Object::string_literal(text)]),
                    Operation::new("ET", vec![]),
                ],
            };
            let content_id = doc.add_object(Stream::new(dictionary! {}, content.encode().unwrap()));
            let page_id = doc.add_object(dictionary! {
                "Type" => "Page",
                "Parent" => pages_id,
                "Contents" => content_id,
            });
            page_ids.push(page_id);
        }

        // 在第 1 页添加指向第 2 页的链接注释，验证裁切第 1 页时不会把第 2、3 页拖进来。
        let annot_id = doc.add_object(dictionary! {
            "Type" => "Annot",
            "Subtype" => "Link",
            "Dest" => vec![Object::Reference(page_ids[1]), Object::Name(b"Fit".to_vec())],
        });
        if let Ok(Object::Dictionary(page1)) = doc.get_object_mut(page_ids[0]) {
            page1.set("Annots", vec![Object::Reference(annot_id)]);
        }

        doc.objects.insert(
            pages_id,
            Object::Dictionary(dictionary! {
                "Type" => "Pages",
                "Kids" => page_ids.iter().map(|&id| Object::Reference(id)).collect::<Vec<_>>(),
                "Count" => page_ids.len() as i64,
                "MediaBox" => vec![0.into(), 0.into(), 595.into(), 842.into()],
                "Resources" => resources_id,
            }),
        );
        let catalog_id = doc.add_object(dictionary! {
            "Type" => "Catalog",
            "Pages" => pages_id,
        });
        doc.trailer.set("Root", catalog_id);
        doc.save(&src_pdf).unwrap();

        let extracted = extract_pages(&ExtractRequest {
            inputs: vec![ExtractInput {
                path: src_pdf.to_string_lossy().into_owned(),
                ranges: vec![[1, 1]],
            }],
            output_path: out_pdf.to_string_lossy().into_owned(),
        })
        .unwrap();
        assert_eq!(extracted.page_count, 1);

        let out_doc = load_pdf(&out_pdf).unwrap();
        assert_eq!(out_doc.get_pages().len(), 1);
        let page_obj_count = out_doc
            .objects
            .values()
            .filter(|o| matches!(o, Object::Dictionary(d) if matches!(d.get(b"Type").ok(), Some(Object::Name(n)) if n == b"Page")))
            .count();
        assert_eq!(page_obj_count, 1);

        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn ffi_handles_null_empty_and_corrupt_inputs_without_panic() {
        let dir = temp_dir("corrupt_ffi");
        let bad_pdf = dir.join("corrupt.pdf");
        fs::write(&bad_pdf, b"not a valid pdf %%%").unwrap();

        unsafe {
            let null_inspect = litang_pdf_inspect(std::ptr::null());
            let null_text = CStr::from_ptr(null_inspect).to_str().unwrap().to_owned();
            litang_pdf_free_string(null_inspect);
            assert!(null_text.contains(r#""ok":false"#));

            let empty = CString::new("").unwrap();
            let empty_scan = litang_pdf_scan_headings(empty.as_ptr());
            let empty_text = CStr::from_ptr(empty_scan).to_str().unwrap().to_owned();
            litang_pdf_free_string(empty_scan);
            assert!(empty_text.contains(r#""ok":false"#));

            let bad_c = CString::new(bad_pdf.to_string_lossy().as_ref()).unwrap();
            let bad_inspect = litang_pdf_inspect(bad_c.as_ptr());
            let bad_text = CStr::from_ptr(bad_inspect).to_str().unwrap().to_owned();
            litang_pdf_free_string(bad_inspect);
            assert!(bad_text.contains(r#""ok":false"#));

            let buf = litang_pdf_alloc(16);
            assert!(!buf.is_null());
            litang_pdf_free(buf, 16);
            litang_pdf_free(std::ptr::null_mut(), 0);
            litang_pdf_free_string(std::ptr::null_mut());
        }

        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn cyclic_dest_and_outline_do_not_overflow_stack() {
        let mut doc = Document::with_version("1.5");
        let loop_id = doc.new_object_id();
        doc.objects.insert(
            loop_id,
            Object::Dictionary(dictionary! {
                "D" => Object::Reference(loop_id),
            }),
        );
        assert_eq!(resolve_dest_array_page(&doc, &Object::Reference(loop_id)), None);

        let outline_id = doc.new_object_id();
        doc.objects.insert(
            outline_id,
            Object::Dictionary(dictionary! {
                "Title" => Object::string_literal("Loop"),
                "First" => outline_id,
                "Next" => outline_id,
            }),
        );
        let mut visited = HashSet::new();
        let mut out = Vec::new();
        collect_outlines(
            &doc,
            Some(outline_id),
            0,
            &HashMap::new(),
            &HashMap::new(),
            &mut visited,
            &mut out,
        );
        assert!(out.is_empty());
    }

    #[test]
    fn invalid_ranges_fail_without_leaving_part_file() {
        let dir = temp_dir("invalid_ranges");
        let src_pdf = dir.join("src.pdf");
        let out_pdf = dir.join("out.pdf");
        build_sample_pdf(&src_pdf, &["Page 1", "Page 2"], &[]);

        let err = extract_pages(&ExtractRequest {
            inputs: vec![ExtractInput {
                path: src_pdf.to_string_lossy().into_owned(),
                ranges: vec![[5, 8], [2, 1]],
            }],
            output_path: out_pdf.to_string_lossy().into_owned(),
        })
        .unwrap_err();
        assert!(err.contains("未导出任何页面"));
        assert!(!PathBuf::from(format!("{}.part", out_pdf.display())).exists());
        assert!(!out_pdf.exists());

        let _ = fs::remove_dir_all(&dir);
    }
}
