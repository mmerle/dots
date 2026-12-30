require("actions.git")
require("actions.files")
require("actions.projects")
require("actions.review")
require("keymaps")
require("extensions.navigator").setup()

-- programs to start again after a server restart
rex.set("resume.trust.mdd", { command = { "mdd", rex.match.under("~") } })
rex.set("resume.trust.lazygit", { command = { "lazygit" }, detect = true })
