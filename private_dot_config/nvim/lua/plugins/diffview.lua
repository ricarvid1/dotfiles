return {
  {
    "sindrets/diffview.nvim",
    opts = {
      view = {
        -- Standard 2-way diff (normal diffs, PR reviews, file history)
        default = {
          layout = "diff2_horizontal",
        },
        -- 3-way/4-way merge conflict views
        merge_tool = {
          layout = "diff3_horizontal",
        },
        file_history = {
          layout = "diff2_horizontal",
        },
      },
      -- Right side of a range stays the working tree so LSP still works.
      default_args = {
        DiffviewOpen = { "--imply-local" },
      },
    },
    config = function(_, opts)
      require("diffview").setup(opts)

      -- Always compare against the merge-base (git's three-dot / common ancestor)
      -- rather than the other branch tip. `:DiffviewOpen main` becomes
      -- `main...HEAD`; `A..B` becomes `A...B`.
      local diffview = require("diffview")
      local open = diffview.open

      local function git_ok(args)
        vim.fn.system(vim.list_extend({ "git" }, args))
        return vim.v.shell_error == 0
      end

      local function in_merge_or_rebase()
        for _, name in ipairs({ "MERGE_HEAD", "REBASE_HEAD", "REVERT_HEAD", "CHERRY_PICK_HEAD" }) do
          local path = vim.fn.systemlist({ "git", "rev-parse", "--git-path", name })[1]
          if path and vim.v.shell_error == 0 and vim.uv.fs_stat(path) then
            return true
          end
        end
        return false
      end

      local function default_symdiff()
        for _, ref in ipairs({ "origin/HEAD", "origin/main", "origin/master", "main", "master" }) do
          if git_ok({ "rev-parse", "--verify", "--quiet", ref }) then
            return ref .. "...HEAD"
          end
        end
      end

      local function rewrite_rev(rev)
        if rev:find("...", 1, true) then
          return rev
        end
        -- Single-commit forms (`git show` style): leave alone.
        if rev:find("%^!") or rev:find("%^@") or rev:find("%^%-") then
          return rev
        end
        local left, right = rev:match("^(.-)%.%.(.+)$")
        if left and right then
          return left .. "..." .. right
        end
        local left_only = rev:match("^(.-)%.%.$")
        if left_only then
          return left_only .. "...HEAD"
        end
        local right_only = rev:match("^%.%.(.+)$")
        if right_only then
          return "HEAD..." .. right_only
        end
        return rev .. "...HEAD"
      end

      local function with_merge_base(args)
        args = vim.list_extend({}, args or {})

        local rev_i ---@type integer|nil
        local staged = false
        for i, a in ipairs(args) do
          if a == "--" then
            break
          end
          if a == "--cached" or a == "--staged" then
            staged = true
          elseif not vim.startswith(a, "-") and not rev_i then
            rev_i = i
          end
        end

        -- Index / staged views are not branch comparisons.
        if staged then
          return args
        end

        if rev_i then
          args[rev_i] = rewrite_rev(args[rev_i])
          return args
        end

        -- Keep the merge tool when no rev was given during a merge/rebase.
        if in_merge_or_rebase() then
          return args
        end

        local base = default_symdiff()
        if base then
          table.insert(args, 1, base)
        end
        return args
      end

      diffview.open = function(args)
        open(with_merge_base(args))
      end
    end,
  },
}
