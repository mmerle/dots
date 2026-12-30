local panes = require("panes")

local launch = [[
if [ "$1" = branch ]; then
  for ref in "$(git symbolic-ref -q --short refs/remotes/origin/HEAD)" origin/main origin/master main master; do
    if [ -n "$ref" ] && git merge-base HEAD "$ref" >/dev/null 2>&1; then
      exec env PLANNOTATOR_TUI_DELIVER_CMD=/usr/bin/pbcopy plannotator-tui review --base "$ref"
    fi
  done
  echo "No default branch (origin/HEAD, main, or master) to compare against."
  exit 1
fi

changes=$(git status --porcelain --untracked-files=normal) || exit
[ -n "$changes" ] || { echo "No uncommitted changes to review."; exit 1; }
exec env PLANNOTATOR_TUI_DELIVER_CMD=/usr/bin/pbcopy plannotator-tui review
]]

for _, name in ipairs({ "uncommitted", "branch" }) do
  local command = { "sh", "-c", launch, "review", name }
  local title = "Review " .. name:gsub("^%l", string.upper)
  rex.action{ name = "review_" .. name, title = title .. " Split", run = function(ctx)
    return panes.split(ctx, { command = command })
  end }
  rex.action{ name = "review_" .. name .. "_float", title = title .. " Float", run = function(ctx)
    return panes.float(ctx, "review-" .. name, command)
  end }
  rex.action{ name = "review_" .. name .. "_tab", title = title .. " Tab", run = function(ctx)
    local window = assert(rex.session.new_window{
      window_label = title,
      focus = true,
      layout = rex.layout.block{
        flavor = "com.superlogical.terminal.shell",
        options = { command = command, cwd = panes.directory(ctx) },
      },
    })
    if ctx.client_id then
      rex.client.queue("client.tab.goto", { index = -1 })
    end
    return window
  end }
end
