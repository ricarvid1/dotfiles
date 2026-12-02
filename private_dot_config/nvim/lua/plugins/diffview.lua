return {
  {
    "sindrets/diffview.nvim",
    opts = {
      view = {
        -- Standard 2-way diff (normal diffs, PR reviews, file history)
        default = {
          layout = "diff2_vertical",
        },
        -- 3-way/4-way merge conflict views
        merge_tool = {
          layout = "diff3_vertical",
        },
      },
    },
  },
}
