// Compare paths by distance travelled, independent of writing speed and size.
const N: usize = 64;
pub type Point = [f32; 2];

fn distance(a: Point, b: Point) -> f32 {
    (a[0] - b[0]).hypot(a[1] - b[1])
}

fn sample(path: &[Point]) -> Option<[Point; N]> {
    let length: f32 = path.windows(2).map(|p| distance(p[0], p[1])).sum();
    if !length.is_finite() || length < 0.001 {
        return None;
    }
    let mut out = [[0.; 2]; N];
    let mut index = 0;
    let mut start = 0.;
    for w in path.windows(2) {
        let span = distance(w[0], w[1]);
        if span == 0. {
            continue;
        }
        while index < N && length * (index as f32 / (N - 1) as f32) <= start + span {
            let t = (length * (index as f32 / (N - 1) as f32) - start) / span;
            out[index] = std::array::from_fn(|a| w[0][a] + t * (w[1][a] - w[0][a]));
            index += 1;
        }
        start += span;
    }
    let mut center = [0.; 2];
    let mut scale: f32 = 0.;
    for axis in 0..2 {
        let lo = out.iter().map(|p| p[axis]).fold(f32::INFINITY, f32::min);
        let hi = out
            .iter()
            .map(|p| p[axis])
            .fold(f32::NEG_INFINITY, f32::max);
        center[axis] = (lo + hi) / 2.;
        scale = scale.max(hi - lo);
    }
    if scale < 0.001 {
        return None;
    }
    Some(out.map(|p| [(p[0] - center[0]) / scale, (p[1] - center[1]) / scale]))
}

// Close small gaps and compensate for the trackpad's unequal axis lengths.
fn outline(points: &[Point; N]) -> [Point; N] {
    let mut ring = [[0.; 2]; N + 1];
    for axis in 0..2 {
        let radius = points
            .iter()
            .map(|p| p[axis].abs())
            .fold(0., f32::max)
            .max(0.27);
        for i in 0..N {
            ring[i][axis] = points[i][axis] / radius;
        }
    }
    ring[N] = ring[0];
    sample(&ring).unwrap_or(*points)
}

pub fn score(a: &[Point], b: &[Point]) -> f32 {
    let (Some(a), Some(b)) = (sample(a), sample(b)) else {
        return 1.;
    };
    // Closed outlines can start anywhere and run in either direction.
    if distance(a[0], a[N - 1]) < 0.38 && distance(b[0], b[N - 1]) < 0.38 {
        let a = outline(&a);
        let b = outline(&b);
        let len = N - 1;
        let mut best = f32::INFINITY;
        for start in 0..len {
            for step in [1, len - 1] {
                let mut sum = 0.;
                for (i, &p) in a[..len].iter().enumerate() {
                    sum += distance(p, b[(start + i * step) % len]);
                    if sum >= best {
                        break;
                    }
                }
                best = best.min(sum);
            }
        }
        return best / len as f32;
    }
    a.into_iter()
        .zip(b)
        .map(|(x, y)| distance(x, y))
        .sum::<f32>()
        / N as f32
}

/// # Safety
/// Each pointer must reference the supplied number of consecutive float pairs.
#[no_mangle]
pub unsafe extern "C" fn tactra_score(a: *const Point, n: usize, b: *const Point, m: usize) -> f32 {
    if a.is_null() || b.is_null() || n > 4096 || m > 4096 {
        return 1.;
    }
    score(
        std::slice::from_raw_parts(a, n),
        std::slice::from_raw_parts(b, m),
    )
}

#[test]
fn writing() {
    let l = [[0., 0.], [0., 1.], [1., 1.]];
    assert!(score(&l, &[[3., 2.], [3., 3.], [3., 4.], [5., 4.]]) < 0.001);
    assert!(score(&l, &[[0., 0.], [1., 0.], [1., 1.]]) > 0.2);
    assert!(score(&l, &[[0., 0.], [1., 1.]]) > 0.16);
    assert_eq!(score(&l, &[]), 1.);
    assert_eq!(score(&l, &[[f32::NAN, 0.]; 2]), 1.);
}

#[test]
fn closed_outline() {
    let circle = |phase: f32, dir: f32| {
        (0..=90)
            .map(|i| {
                let angle = phase + dir * i as f32 * std::f32::consts::TAU / 90.;
                [angle.cos(), angle.sin()]
            })
            .collect::<Vec<_>>()
    };
    let path = circle(0., 1.);
    let mut oval = circle(1.4, -1.);
    oval.truncate(83);
    for p in &mut oval {
        p[0] *= 0.62;
    }
    assert!(score(&path, &oval) < 0.1);
    assert!(score(&path, &circle(1.4, -1.)) < 0.03);
    assert!(score(&path, &circle(2., 1.)) < 0.03);
    assert!(score(&path, &[[0., 0.], [0., 1.], [1., 1.]]) > 0.2);
}
