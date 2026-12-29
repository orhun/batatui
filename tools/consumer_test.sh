#!/bin/sh
# Build and check the public API from packages outside this source tree:
# 1. Local workspace member consumer.
# 2. Standalone fetched .Git consumer (exercises Blood's fetched-package rules).
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
d=$(mktemp -d)
trap 'rm -rf "$d"' EXIT

cat > "$d/expected" <<'FRAME'
┌Test─────────┐
│Hello        │
└─────────────┘
FRAME

cat > "$d/main.blood" <<'BLOOD'
namespace app
pub struct Demo {}
impl batatui.Application for Demo {
    fn view(mut app: Self, mut frame: batatui.Frame, now: std.time.Timestamp) {
        let _ = now
        let area = frame.buffer.area
        frame.render_widget(batatui.Block { title: "Demo" }, area)
    }
    fn on_event(mut app: Self, event: batatui.Event, area: batatui.Rect) -> batatui.Action {
        let _ = event
        let _ = area
        .Quit
    }
}
priv fn check_interactive() needs { std.sys.Tty, std.sys.Stdio, std.os.Libc, std.sys.Clock } fails { std.sys.IoError } {
    let demo = Demo {}
    batatui.run_app(mut demo, batatui.Options {})?
}
pub fn main() needs { std.sys.Stdio } fails { std.sys.IoError } {
    let area = batatui.rect(0,0,15,3)
    let f = batatui.Terminal {}.frame(area)
    let w = batatui.Bordered { block: batatui.Block { title: "Test" }, content: "Hello" }
    f.render_widget(w,area)
    std.sys.Stdio.write_out(f.buffer.plain())?
}
BLOOD

# 1. Local workspace consumer.
mkdir -p "$d/ws/app" "$d/ws/rat"
cp "$root/package.blood" "$d/ws/rat/"
cp -R "$root/src" "$d/ws/rat/"
cp "$d/main.blood" "$d/ws/app/main.blood"
echo 'Workspace { members: ["app","rat"] }' > "$d/ws/workspace.blood"
echo 'Package { name: "app", entry: "app.main", deps: [Dep { name: "batatui", allow_ffi: true }] }' > "$d/ws/app/package.blood"
(
    cd "$d/ws"
    blood check
    blood run app.main > "$d/actual_ws"
)
diff -u "$d/expected" "$d/actual_ws"

# 2. Standalone fetched .Git consumer pinning a revision of the full repository.
mkdir -p "$d/repo"
cp "$root/workspace.blood" "$root/package.blood" "$d/repo/"
cp -R "$root/src" "$root/gallery" "$d/repo/"
(
    cd "$d/repo"
    git init -q
    git add workspace.blood package.blood src gallery
    git -c user.name="Batatui Test" -c user.email="test@example.com" commit -qm "snapshot"
)
rev=$(git -C "$d/repo" rev-parse HEAD)

mkdir -p "$d/git-consumer"
cp "$d/main.blood" "$d/git-consumer/main.blood"
cat > "$d/git-consumer/package.blood" <<EOF
Package {
    name: "app"
    entry: "app.main"
    deps: [
        Dep {
            name: "batatui"
            source: .Git { url: "file://$d/repo", rev: "$rev" }
            caps: [.Clock, .Stdio, .Tty]
            allow_ffi: true
        }
    ]
}
EOF
(
    cd "$d/git-consumer"
    blood pkg lock
    blood check
    blood run app.main > "$d/actual_git"
)
diff -u "$d/expected" "$d/actual_git"

echo 'External Blood packages (workspace and fetched .Git) passed'
