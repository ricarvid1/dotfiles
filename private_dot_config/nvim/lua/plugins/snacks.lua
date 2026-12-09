return {
  {
    "folke/snacks.nvim",
    opts = {
      debug = { enabled = true },
      picker = {
        sources = {
          explorer = {
            win = {
              list = {
                wo = {
                  number = true,
                  relativenumber = true,
                },
              },
            },
          },
        },
      },
    },
  },
}
