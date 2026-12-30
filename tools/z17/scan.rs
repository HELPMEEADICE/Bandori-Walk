use std::{
    array::from_fn,
    fs::{read, File},
    io::{BufWriter, Write},
};
type V = [f32; 3];
fn sub(a: V, b: V) -> V {
    from_fn(|i| a[i] - b[i])
}
fn dot(a: V, b: V) -> f32 {
    a[0] * b[0] + a[1] * b[1] + a[2] * b[2]
}
fn cross(a: V, b: V) -> V {
    from_fn(|i| a[(i + 1) % 3] * b[(i + 2) % 3] - a[(i + 2) % 3] * b[(i + 1) % 3])
}
#[derive(Clone, Copy)]
struct Tri {
    v: [V; 3],
    n: V,
    id: [u32; 3],
}
#[derive(Clone, Copy)]
struct Box3 {
    lo: V,
    hi: V,
}
impl Box3 {
    fn intersects(self, b: Self) -> bool {
        (0..3).all(|i| self.lo[i] <= b.hi[i] + 0.001 && b.lo[i] <= self.hi[i] + 0.001)
    }
    fn extend(&mut self, v: V) {
        for i in 0..3 {
            self.lo[i] = self.lo[i].min(v[i]);
            self.hi[i] = self.hi[i].max(v[i])
        }
    }
}
fn bounds(t: &[Tri]) -> Box3 {
    let mut b = Box3 {
        lo: t[0].v[0],
        hi: t[0].v[0],
    };
    for a in t {
        for v in a.v {
            b.extend(v)
        }
    }
    b
}
struct Node {
    b: Box3,
    l: usize,
    r: usize,
    child: usize,
}
fn build(t: &mut [Tri], l: usize, h: &mut Vec<Node>) -> usize {
    let b = bounds(t);
    let i = h.len();
    h.push(Node {
        b,
        l,
        r: l + t.len(),
        child: 0,
    });
    if t.len() > 10 {
        let d = sub(b.hi, b.lo);
        let k = (0..3).max_by(|&a, &b| d[a].total_cmp(&d[b])).unwrap();
        let mid = t.len() / 2;
        let key = |a: &Tri| a.v[0][k] + a.v[1][k] + a.v[2][k];
        t.select_nth_unstable_by(mid, |a, b| key(a).total_cmp(&key(b)));
        build(&mut t[..mid], l, h);
        h[i].child = build(&mut t[mid..], l + mid, h);
    }
    i
}
fn compare(a: &Tri, b: &Tri, out: &mut impl Write) {
    let cos = dot(a.n, b.n);
    if cos.abs() < 0.999998 {
        return;
    }
    let mut dist = 0f32;
    for x in b.v {
        dist = dist.max(dot(sub(x, a.v[0]), a.n).abs());
        if dist > 0.001 {
            return;
        }
    }
    // Clip in local coordinates against the three inward edge planes.
    let mut p = [[0.; 3]; 8];
    let mut len = 3;
    for i in 0..3 {
        p[i] = sub(b.v[i], a.v[0])
    }
    for i in 0..3 {
        let v = sub(a.v[i], a.v[0]);
        let e = cross(a.n, sub(a.v[(i + 1) % 3], a.v[i]));
        let q = p;
        let count = len;
        len = 0;
        let mut x = q[count - 1];
        let mut dx = dot(sub(x, v), e);
        for &y in &q[..count] {
            let dy = dot(sub(y, v), e);
            if (dx < 0.) != (dy < 0.) {
                p[len] = from_fn(|k| x[k] + (y[k] - x[k]) * (dx / (dx - dy)));
                len += 1
            }
            if dy >= 0. {
                p[len] = y;
                len += 1
            }
            x = y;
            dx = dy;
        }
        if len < 3 {
            return;
        }
    }
    let area = (1..len - 1)
        .map(|i| dot(a.n, cross(sub(p[i], p[0]), sub(p[i + 1], p[0]))))
        .sum::<f32>()
        .abs()
        * 0.5;
    if area < 0.000001 {
        return;
    }
    let center: V =
        from_fn(|k| a.v[0][k] + p[..len].iter().map(|v| v[k]).sum::<f32>() / len as f32);
    let exact = a.v.iter().all(|v| b.v.contains(v));
    for x in a.id.into_iter().chain(b.id).chain([exact as u32]) {
        out.write_all(&x.to_le_bytes()).unwrap()
    }
    for x in center.into_iter().chain(a.n).chain([area, dist, cos]) {
        out.write_all(&x.to_le_bytes()).unwrap()
    }
}
fn walk(i: usize, j: usize, h: &[Node], t: &[Tri], out: &mut impl Write) {
    let a = &h[i];
    let b = &h[j];
    if !a.b.intersects(b.b) {
        return;
    }
    if i == j && a.child != 0 {
        walk(i + 1, i + 1, h, t, out);
        walk(i + 1, a.child, h, t, out);
        walk(a.child, a.child, h, t, out)
    } else if a.child != 0 && a.r - a.l >= b.r - b.l {
        walk(i + 1, j, h, t, out);
        walk(a.child, j, h, t, out)
    } else if b.child != 0 {
        walk(i, j + 1, h, t, out);
        walk(i, b.child, h, t, out)
    } else {
        for x in a.l..a.r {
            let bb = bounds(&t[x..=x]);
            for y in b.l.max(x + 1)..b.r {
                if bb.intersects(bounds(&t[y..=y])) {
                    compare(&t[x], &t[y], out)
                }
            }
        }
    }
}
fn main() {
    for path in std::env::args().skip(1) {
        let buf = read(&path).unwrap();
        let mut words = buf
            .chunks_exact(4)
            .map(|a| u32::from_le_bytes(a.try_into().unwrap()));
        let mut next = || words.next().unwrap();
        let mut meshes = Vec::new();
        let mut tris = Vec::new();
        let mut obj = 0;
        loop {
            match next() {
                0 => break,
                1 => {
                    let mut m = Vec::new();
                    for _ in 0..next() {
                        let v: Vec<V> = (0..next())
                            .map(|_| from_fn(|_| f32::from_bits(next())))
                            .collect();
                        let n = next();
                        let ix: Vec<u32> = if n == 0 {
                            (0..v.len() as u32).collect()
                        } else {
                            (0..n).map(|_| next()).collect()
                        };
                        m.push((v, ix))
                    }
                    meshes.push(m)
                }
                2 => {
                    let m = &meshes[next() as usize];
                    let xf: [V; 4] = from_fn(|_| from_fn(|_| f32::from_bits(next())));
                    for (s, (pos, ix)) in m.iter().enumerate() {
                        let w: Vec<V> = pos
                            .iter()
                            .map(|v| {
                                from_fn(|k| {
                                    xf[3][k] + (xf[0][k] * v[0] + xf[1][k] * v[1] + xf[2][k] * v[2])
                                })
                            })
                            .collect();
                        for (j, ids) in ix.chunks_exact(3).enumerate() {
                            let v: [V; 3] = from_fn(|i| w[ids[i] as usize]);
                            let n = cross(sub(v[1], v[0]), sub(v[2], v[0]));
                            let length = dot(n, n).sqrt();
                            if length > 0.000002 {
                                tris.push(Tri {
                                    v,
                                    n: n.map(|x| x / length),
                                    id: [obj, s as u32, j as u32],
                                })
                            }
                        }
                    }
                    obj += 1
                }
                _ => panic!(),
            }
        }
        drop(meshes);
        drop(buf);
        println!("{} {} {}", path, obj, tris.len());
        let mut h = Vec::new();
        build(&mut tris, 0, &mut h);
        let mut out = BufWriter::new(File::create(path + ".hits").unwrap());
        walk(0, 0, &h, &tris, &mut out);
    }
}
