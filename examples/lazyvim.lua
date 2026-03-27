return {
  {
    "YOUR_GITHUB_USER/avante-openai-compat.nvim",
    main = "avante_openai_compat",
    event = "VeryLazy",
    dependencies = {
      {
        "yetone/avante.nvim",
        build = "make",
        dependencies = {
          "nvim-lua/plenary.nvim",
          "MunifTanjim/nui.nvim",
          "nvim-tree/nvim-web-devicons",
          "MeanderingProgrammer/render-markdown.nvim",
          "nvim-treesitter/nvim-treesitter",
        },
      },
    },
    opts = {
      default_provider = "openai",
      default_model = "gpt-4o-mini",
      providers = {
        openai = {
          endpoint = "https://api.openai.com/v1",
          api_key_env = "OPENAI_API_KEY",
          models = {
            { id = "gpt-4o-mini", name = "GPT-4o Mini" },
          },
        },
      },
    },
  },
}
