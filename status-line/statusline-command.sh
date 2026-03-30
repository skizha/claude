#!/bin/sh

input=$(cat)

model=$(echo "$input" | jq -r '.model.display_name // "Unknown Model"')
used=$(echo "$input" | jq -r '.context_window.used_percentage // empty')
worktree=$(echo "$input" | jq -r '.worktree.name // empty')
total_cost=$(echo "$input" | jq -r '.cost.total_cost_usd // empty')
current_dir=$(echo "$input" | jq -r '.worktree.original_cwd // .cwd // empty')
rl_5h_pct=$(echo "$input" | jq -r '.rate_limits.five_hour.used_percentage // empty' | awk '{printf "%.0f", $1}')
rl_5h_reset=$(echo "$input" | jq -r '.rate_limits.five_hour.resets_at // empty')
rl_7d_pct=$(echo "$input" | jq -r '.rate_limits.seven_day.used_percentage // empty' | awk '{printf "%.0f", $1}')
rl_7d_reset=$(echo "$input" | jq -r '.rate_limits.seven_day.resets_at // empty')
session_id=$(echo "$input" | jq -r '.session_id // empty')
vim_mode=$(echo "$input" | jq -r '.vim.mode // empty')

# ── Context usage ────────────────────────────────────────────────────────────
if [ -n "$used" ]; then
  used_display=$(printf "%.0f" "$used")
  usage_str="${used_display}%"
else
  usage_str="0%"
fi

# ── Worktree ─────────────────────────────────────────────────────────────────
if [ -n "$worktree" ]; then
  worktree_str="${worktree}"
else
  worktree_str="main"
fi

# ── Colors ───────────────────────────────────────────────────────────────────
GREEN='\033[32m'
YELLOW='\033[33m'
RED='\033[31m'
CYAN='\033[36m'
BLUE='\033[34m'
MAGENTA='\033[35m'
DIM='\033[2m'
RESET='\033[0m'

# ── Git info ─────────────────────────────────────────────────────────────────
git_str=""
if git -C "${current_dir:-.}" rev-parse --git-dir > /dev/null 2>&1; then
  branch=$(git -C "${current_dir:-.}" branch --show-current 2>/dev/null)
  [ -z "$branch" ] && branch=$(git -C "${current_dir:-.}" rev-parse --abbrev-ref HEAD 2>/dev/null)
  staged=$(git -C "${current_dir:-.}" diff --cached --numstat 2>/dev/null | wc -l | tr -d ' ')
  modified=$(git -C "${current_dir:-.}" diff --numstat 2>/dev/null | wc -l | tr -d ' ')
  untracked=$(git -C "${current_dir:-.}" ls-files --others --exclude-standard 2>/dev/null | wc -l | tr -d ' ')

  git_str="$branch"
  [ "$staged" -gt 0 ]    && git_str="${git_str} $(printf "${GREEN}+${staged}${RESET}")"
  [ "$modified" -gt 0 ]  && git_str="${git_str} $(printf "${YELLOW}~${modified}${RESET}")"
  [ "$untracked" -gt 0 ] && git_str="${git_str} $(printf "${RED}?${untracked}${RESET}")"
else
  git_str="no git"
fi

# ── Cost ─────────────────────────────────────────────────────────────────────
if [ -n "$total_cost" ]; then
  cost_display=$(awk "BEGIN { printf \"%.4f\", $total_cost }")
  block_str="\$${cost_display}"
else
  block_str="\$0.0000"
fi

# ── Progress bar ─────────────────────────────────────────────────────────────
make_bar() {
  pct="$1"
  width=10
  filled=$(( pct * width / 100 ))
  bar=""
  i=0
  while [ $i -lt $filled ]; do bar="${bar}█"; i=$(( i + 1 )); done
  while [ $i -lt $width ]; do bar="${bar}░"; i=$(( i + 1 )); done
  printf "%s" "$bar"
}

# ── Context bar ──────────────────────────────────────────────────────────────
ctx_pct=${used_display:-0}
if [ "$ctx_pct" -ge 90 ]; then ctx_color="$RED"
elif [ "$ctx_pct" -ge 70 ]; then ctx_color="$YELLOW"
else ctx_color="$GREEN"
fi
ctx_bar=$(make_bar "$ctx_pct")

# ── Rate limit formatter ──────────────────────────────────────────────────────
format_rl() {
  pct="$1"
  reset_ts="$2"
  label="$3"
  [ -z "$pct" ] && return
  if [ "$pct" -ge 90 ]; then color="$RED"
  elif [ "$pct" -ge 70 ]; then color="$YELLOW"
  else color="$GREEN"
  fi
  reset_time=$(date -r "$reset_ts" "+%-I:%M%p" 2>/dev/null || date -d "@$reset_ts" "+%-I:%M%p" 2>/dev/null)
  bar=$(make_bar "$pct")
  printf "${color}${label} ${bar} ${pct}%% resets ${reset_time}${RESET}"
}

rate_limit_str="$(format_rl "$rl_5h_pct" "$rl_5h_reset" "5h")"
# Uncomment to also show 7-day rate limit:
# rl_7d_str="$(format_rl "$rl_7d_pct" "$rl_7d_reset" "7d")"

# ── Directory display ─────────────────────────────────────────────────────────
repo_root=$(cd "$current_dir" 2>/dev/null && git rev-parse --show-toplevel 2>/dev/null || echo "$current_dir")
dir_display=$(basename "$repo_root")

# ── Vim mode indicator ────────────────────────────────────────────────────────
vim_str=""
if [ -n "$vim_mode" ]; then
  case "$vim_mode" in
    normal)  vim_str="$(printf "${CYAN}[N]${RESET}")" ;;
    insert)  vim_str="$(printf "${GREEN}[I]${RESET}")" ;;
    visual)  vim_str="$(printf "${MAGENTA}[V]${RESET}")" ;;
    *)       vim_str="$(printf "${DIM}[${vim_mode}]${RESET}")" ;;
  esac
fi

# ── Line 1: Model | Context | Cost | Rate Limit ───────────────────────────────
line1="🤖 ${model} | 🧠 ${ctx_color}${ctx_bar} ${usage_str}${RESET} | 💰 ${block_str}"
[ -n "$rate_limit_str" ] && line1="${line1} | ⏱️  ${rate_limit_str}"
[ -n "$vim_str" ] && line1="${line1} | ${vim_str}"

# ── Line 2: Directory | Worktree | Branch ─────────────────────────────────────
line2="📁 ${CYAN}${dir_display}${RESET} | 🌳 ${worktree_str} | 🌿 ${git_str}"

printf "%b\n%b\n" "$line1" "$line2"
