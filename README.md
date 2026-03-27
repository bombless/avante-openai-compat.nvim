# avante-openai-compat.nvim

把 `avante.nvim` 包装成一个更容易分发的 OpenAI-compatible provider 插件。

目标是让 LazyVim 用户只需要：

1. 在 `lazy.nvim` 里添加这个 GitHub 仓库
2. 运行一次引导命令或填一个很小的配置
3. 直接开始用 `:AvanteChat`

这个仓库不依赖 `OpenClaw`。你原来本机那套 `openclaw.json` 逻辑已经被抽成通用 provider 配置。

## 功能

- 支持任意 OpenAI-compatible endpoint
- 支持多个 provider / 多个 model
- 支持环境变量 API key 或直接写入本地配置文件
- 支持在 Neovim 里切换当前模型
- 自动把当前选择同步给 `avante.nvim`
- 提供 `:AvanteAskNew` 便捷新会话命令

## LazyVim 用法

在 `~/.config/nvim/lua/plugins/avante-compat.lua` 新建一个文件：

```lua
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
    opts = {},
  },
}
```

然后启动 Neovim，执行：

```vim
:AvanteCompatBootstrap
```

按提示填：

- provider 名称
- endpoint
- model id
- model 展示名
- API key 来源

完成后就可以直接：

```vim
:AvanteChat
```

## 推荐做法

推荐把 API key 放到环境变量里，而不是写进配置文件。

例如：

```bash
export OPENAI_API_KEY="sk-..."
```

然后在引导命令里把 API key source 选成 `Environment variable`，变量名填 `OPENAI_API_KEY`。

## 生成的本地文件

默认会用两个本地文件：

- `stdpath("config") .. "/avante-openai-compat.json"`
- `stdpath("state") .. "/avante-openai-compat-model.ini"`

第一个保存 provider 列表，第二个保存当前选择的 `provider/model`。

## 不想走交互配置

也可以直接在 LazyVim 里内联配置：

```lua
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
            { id = "gpt-4.1", name = "GPT-4.1" },
          },
        },
        deepseek = {
          endpoint = "https://api.deepseek.com",
          api_key_env = "DEEPSEEK_API_KEY",
          models = {
            { id = "deepseek-chat", name = "DeepSeek Chat" },
          },
        },
      },
      avante = {
        behaviour = {
          auto_suggestions = false,
        },
      },
    },
  },
}
```

## 命令

- `:AvanteCompatBootstrap`
  - 交互式创建或更新 provider 配置
- `:AvanteCompatEditConfig`
  - 打开本地 JSON 配置
- `:AvanteCompatModels`
  - 选择当前模型
- `:AvanteCompatUse provider/model`
  - 直接切换到指定模型
- `:AvanteCompatCurrent`
  - 显示当前模型和 endpoint
- `:AvanteCompatSync`
  - 手动同步到 Avante
- `:AvanteAskNew`
  - 新建一个 Avante 会话

## 配置结构

交互引导写出的 JSON 结构大致是：

```json
{
  "default_provider": "openai",
  "default_model": "gpt-4o-mini",
  "providers": {
    "openai": {
      "endpoint": "https://api.openai.com/v1",
      "api_key_env": "OPENAI_API_KEY",
      "models": [
        {
          "id": "gpt-4o-mini",
          "name": "GPT-4o Mini"
        }
      ]
    }
  }
}
```

## 发布建议

把这个目录推到 GitHub 之后，别人就能按上面的 LazyVim 方式安装。

最自然的仓库名可以是：

- `avante-openai-compat.nvim`
- `avante-provider-switcher.nvim`

如果你想和你自己现在的配置保持一脉相承，也可以叫：

- `avante-openclaw.nvim`

但如果目标是给别人直接复用，`openai-compat` 这个名字更容易理解。
