#!/bin/bash
# nixpkgs-sync — pin a flake's nixpkgs input to the nixpkgs revision this machine runs.
#
# The machine's nixpkgs revisions are baked in at package build time (from the
# machine flake's own locked inputs); at runtime we only rewrite the local
# flake's flake.lock.
set -euo pipefail

GREEN="\033[0;32m"
YELLOW="\033[1;33m"
BOLD="\033[1m"
RESET="\033[0m"

die() { echo -e "${YELLOW}error:${RESET} $*" >&2; exit 1; }
info() { echo -e "${YELLOW}$*${RESET}"; }
ok() { echo -e "${GREEN}✅ $*${RESET}"; }

# {"<input-name>": {"rev": ..., "lastModified": ...}, ...}
NIXPKGS_TABLE='@nixpkgsTable@'

SOURCE=""          # key into NIXPKGS_TABLE (e.g. nixpkgs, nixpkgs-unstable)
INPUT="nixpkgs"    # node of the local flake to update

show_help() {
    echo "Usage: nixpkgs-sync [OPTIONS]"
    echo ""
    echo "Pin a flake's nixpkgs input to the nixpkgs revision this machine runs."
    echo ""
    echo "Runs in any directory of a flake (flake.nix is searched upward) and"
    echo "rewrites its flake.lock so the chosen input points at the same nixpkgs"
    echo "revision the local machine's system is built from. Only the 'locked'"
    echo "entry of the input is touched; flake.nix is left alone. nix recomputes"
    echo "the missing hash of the new revision on the next fetch."
    echo ""
    echo "Options:"
    echo "  --source <name>        Which of the machine's nixpkgs inputs to copy from."
    echo "                         Default: 'nixpkgs'. Available: $(jq -r 'keys | join(", ")' <<<"$NIXPKGS_TABLE")"
    echo "  --input <node>         Node of the local flake to update (default: nixpkgs)."
    echo "  -h, --help             Show this help."
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --source)
            [[ $# -ge 2 ]] || die "--source needs a value"
            SOURCE="$2"; shift 2 ;;
        --input)
            [[ $# -ge 2 ]] || die "--input needs a value"
            INPUT="$2"; shift 2 ;;
        -h|--help)
            show_help; exit 0 ;;
        *)
            die "unknown option: $1 (see --help)" ;;
    esac
done

# --------------------------------------------------------------------------
# 1. Find the target flake (walk up from $PWD).
# --------------------------------------------------------------------------
dir="$PWD"
while [[ "$dir" != "/" && ! -f "$dir/flake.nix" ]]; do
    dir="$(dirname "$dir")"
done
[[ -f "$dir/flake.nix" ]] || die "not inside a flake: no flake.nix found at or above $PWD"
LOCK="$dir/flake.lock"
[[ -f "$LOCK" ]] || die "no flake.lock next to $dir/flake.nix — run 'nix flake lock' first"

# --------------------------------------------------------------------------
# 2. Resolve the machine's nixpkgs revision (baked in at build time).
# --------------------------------------------------------------------------
if [[ -z "$SOURCE" ]]; then
    if jq -e '.nixpkgs' <<<"$NIXPKGS_TABLE" >/dev/null 2>&1; then
        SOURCE="nixpkgs"
    elif [[ "$(jq -r 'keys | length' <<<"$NIXPKGS_TABLE")" == "1" ]]; then
        SOURCE="$(jq -r 'keys[0]' <<<"$NIXPKGS_TABLE")"
    else
        die "cannot determine which of the machine's nixpkgs inputs to use; pass --source (available: $(jq -r 'keys | join(", ")' <<<"$NIXPKGS_TABLE"))"
    fi
fi

M_JSON="$(jq -c --arg n "$SOURCE" '.[$n] // empty' <<<"$NIXPKGS_TABLE")"
if [[ -z "$M_JSON" ]]; then
    die "unknown --source '$SOURCE'. Available: $(jq -r 'keys | join(", ")' <<<"$NIXPKGS_TABLE")"
fi
M_REV="$(jq -r '.rev // empty' <<<"$M_JSON")"
[[ -n "$M_REV" ]] || die "the machine's '$SOURCE' input has no locked rev — was this package built from a flake that has such an input?"

# --------------------------------------------------------------------------
# 3. Update the target flake.lock.
# --------------------------------------------------------------------------
T_LOCKED="$(jq -c --arg n "$INPUT" '(if has("nodes") then .nodes else .inputs end)[$n].locked' "$LOCK")"
if [[ -z "$T_LOCKED" || "$T_LOCKED" == "null" ]]; then
    die "input '$INPUT' not found in $LOCK. Available: $(jq -r '(if has("nodes") then .nodes else .inputs end) | keys[]' "$LOCK" | tr '\n' ' ')"
fi
OLD_REV="$(jq -r '.rev // empty' <<<"$T_LOCKED")"

if [[ "$OLD_REV" == "$M_REV" ]]; then
    ok "input '$INPUT' is already at the machine's nixpkgs revision (${M_REV:0:7})"
    exit 0
fi

# One jq pass: outputs a JSON array [newLockedEntry, updatedLockFile].
# The machine's revision is $m.rev; $m.lastModified may be null.
# Target shape is chosen from the lock's 'original' (with the current
# 'locked' entry as fallback), so it also works on stale locks whose
# flake.nix input has already been switched to a github ref.
read -r -d '' JQ_PROG <<'JQ' || true
(if has("nodes") then .nodes else .inputs end) as $nodes
| ($nodes[$tname]) as $t
| ($t.original) as $to
| ($t.locked) as $tl
| ($tl.type // "unknown") as $tltype
| (
    if $to == null or $to.type == null
    then error("input '\($tname)' has no 'original' entry in the lock; run 'nix flake lock' first")
    elif $to.type == "path" or $tltype == "path"
    then error("input '\($tname)' is a local path input; it cannot be synced")
    elif $to.type == "github"
    then (if $to.owner == null or $to.repo == null
          then error("input '\($tname)' has a malformed 'github' original (missing owner/repo)")
          else { lastModified: ($m.lastModified // $tl.lastModified // now), owner: $to.owner, repo: $to.repo, rev: $m.rev, type: "github" }
          end)
    elif $to.type == "git"
    then (if $to.url == null
          then error("input '\($tname)' has a malformed 'git' original (missing url)")
          else { lastModified: ($m.lastModified // $tl.lastModified // now), url: $to.url, rev: $m.rev, type: "git" }
          end)
    elif $to.type == "indirect" and $to.id == "nixpkgs"
    then (if $tltype == "github" and $tl.owner != null and $tl.repo != null
          then { lastModified: ($m.lastModified // $tl.lastModified // now), owner: $tl.owner, repo: $tl.repo, rev: $m.rev, type: "github" }
          else { lastModified: ($m.lastModified // $tl.lastModified // now), owner: "NixOS", repo: "nixpkgs", rev: $m.rev, type: "github" }
          end)
    elif $tltype == "github"
    then (if $tl.owner == null or $tl.repo == null
          then error("input '\($tname)' is locked as a github input but its locked entry is malformed (missing owner/repo)")
          else { lastModified: ($m.lastModified // $tl.lastModified // now), owner: $tl.owner, repo: $tl.repo, rev: $m.rev, type: "github" }
          end)
    else error("input '\($tname)' is a \($to.type) input; nixpkgs-sync can only sync github, git or nixpkgs-registry inputs. If you changed the input in flake.nix, run 'nix flake lock' once, then try again.")
    end
  ) as $new
| [ $new, (if has("nodes") then .nodes[$tname].locked = $new else .inputs[$tname].locked = $new end) ]
JQ

TMPRES="$(mktemp "${LOCK}.tmp.XXXXXX")"
if ! jq -c --argjson m "$M_JSON" --arg tname "$INPUT" "$JQ_PROG" "$LOCK" > "$TMPRES"; then
    rm -f "$TMPRES"
    die "failed to update $LOCK"
fi

NEW_LOCKED="$(jq -c '.[0]' "$TMPRES")"
jq '.[1]' "$TMPRES" > "${TMPRES}.lock"
rm -f "$TMPRES"
chmod --reference="$LOCK" "${TMPRES}.lock"
mv "${TMPRES}.lock" "$LOCK"

NEW_REV="$(jq -r '.rev // empty' <<<"$NEW_LOCKED")"

# --------------------------------------------------------------------------
# 4. Summary.
# --------------------------------------------------------------------------
echo -e "${BOLD}input '${YELLOW}${INPUT}${BOLD}': ${OLD_REV:0:7} → ${NEW_REV:0:7}${RESET}"
echo -e "  machine: nixpkgs '${SOURCE}' at rev ${M_REV}"
info "note: the hash of the new revision will be recomputed by nix on the next fetch."
ok "updated $LOCK"
info "next build (or 'nix flake lock') will fetch that revision."
