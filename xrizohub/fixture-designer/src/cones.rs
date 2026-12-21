//! Alternate periodic parameterization for untrimmed-by-UV STEP cones.
//! A half turn about the cone's own axis changes only the U seam. Curves,
//! vertices, normals, face orientation, assembly placements and units stay put.
use std::collections::HashMap;

fn number(s: &str) -> Option<u32> {
    s.trim().strip_prefix('#')?.parse().ok()
}

fn fields<'a>(s: &'a str, kind: &str) -> Option<Vec<&'a str>> {
    let body = s
        .strip_prefix(kind)?
        .trim()
        .strip_prefix('(')?
        .strip_suffix(')')?;
    let rest = body
        .trim()
        .strip_prefix('\'')?
        .split_once('\'')?
        .1
        .trim()
        .strip_prefix(',')?;
    Some(rest.split(',').map(str::trim).collect())
}

pub(super) fn alternate(input: &[u8]) -> Option<Vec<u8>> {
    let text = std::str::from_utf8(input).ok()?;
    // Only accept explicit 3D trims. Changing a UV reference would require
    // rewriting the matching pcurves as well. Unsupported files stay read-only.
    let (prefix, data) = text.split_once("DATA;")?;
    if !data.contains("CONICAL_SURFACE")
        || [
            "PCURVE",
            "SURFACE_CURVE",
            "SEAM_CURVE",
            "TRIMMED_SURFACE",
            "CURVE_BOUNDED_SURFACE",
            "SURFACE_PATCH",
            "PARAMETRIC_REPRESENTATION_CONTEXT",
            "TRIMMED_CURVE",
            "OFFSET_SURFACE",
            "COMPOSITE_SURFACE",
            "/*",
        ]
        .iter()
        .any(|token| data.contains(token))
    {
        return None;
    }
    let (data, suffix) = data.split_once("ENDSEC;")?;
    if suffix.contains("DATA;") {
        return None;
    }
    let mut index = HashMap::new();
    let mut cones = Vec::new();
    let mut max_id = 0;
    for line in data.split(';') {
        if line.trim().is_empty() {
            continue;
        }
        // A semicolon inside a STEP string or non-simple record is unsupported.
        if line.as_bytes().iter().filter(|&&c| c == b'\'').count() % 2 != 0 {
            return None;
        }
        let (lhs, rhs) = line.split_once('=')?;
        let id = number(lhs)?;
        max_id = max_id.max(id);
        let entity = rhs.trim();
        if entity.starts_with("CONICAL_SURFACE") {
            cones.push(entity);
        } else if entity.starts_with("AXIS2_PLACEMENT_3D") || entity.starts_with("DIRECTION") {
            if index.insert(id, entity).is_some() {
                return None;
            }
        }
        if index.len() > 1_000_000 || cones.len() > 50_000 {
            return None;
        }
    }
    if cones.is_empty() {
        return None;
    }
    let mut out = String::with_capacity(text.len());
    let mut add = String::new();
    let mut cursor = 0;
    for cone in cones {
        let args = fields(cone, "CONICAL_SURFACE")?;
        if args.len() != 3 {
            return None;
        }
        let place = index.get(&number(args[0])?)?;
        let pos = fields(place, "AXIS2_PLACEMENT_3D")?;
        if pos.len() != 3 {
            return None;
        }
        let (origin, axis, reference) = (number(pos[0])?, number(pos[1])?, number(pos[2])?);
        let vector = fields(index.get(&reference)?, "DIRECTION")?;
        if vector.len() != 3 {
            return None;
        }
        let mut xyz = [0.; 3];
        for (k, w) in vector.iter().enumerate() {
            let value = w.trim_matches(['(', ')']).trim().parse::<f64>().ok()?;
            if !value.is_finite() {
                return None;
            }
            xyz[k] = -value;
        }
        let dir = max_id.checked_add(1)?;
        max_id = dir.checked_add(1)?;
        let [x, y, z] = xyz;
        // Clone both records. A cone's AXIS2 or DIRECTION can also be used
        // by a circle, a cylinder or even a component occurrence.
        add.push_str(&format!("#{dir}=DIRECTION('',({x:.17E},{y:.17E},{z:.17E}));\r\n#{max_id}=AXIS2_PLACEMENT_3D('',#{origin},#{axis},#{dir});\r\n"));
        let start = (args[0].as_ptr() as usize).checked_sub(text.as_ptr() as usize)?;
        out.push_str(text.get(cursor..start)?);
        out.push_str(&format!("#{max_id}"));
        cursor = start + args[0].len();
    }
    let end = prefix.len() + 5 + data.len();
    out.push_str(text.get(cursor..end)?);
    out.push_str(&add);
    out.push_str(text.get(end..)?);
    Some(out.into_bytes())
}
