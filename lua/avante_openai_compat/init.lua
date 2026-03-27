local M = {}

local defaults = {
  avante_provider_name = "openai_compat",
  avante_provider_base = "openai",
  avante_mode = "legacy",
  scoped_api_env = "AVANTE_OPENAI_COMPAT_API_KEY",
  config_path = nil,
  state_path = nil,
  default_provider = nil,
  default_model = nil,
  providers = {},
  avante = {},
  notifications = true,
  auto_sync = true,
  commands = {
    sync = "AvanteCompatSync",
    models = "AvanteCompatModels",
    current = "AvanteCompatCurrent",
    bootstrap = "AvanteCompatBootstrap",
    edit_config = "AvanteCompatEditConfig",
    ask_new = "AvanteAskNew",
  },
}

M.opts = nil
M.did_setup = false
M.last_synced_model = nil

local function notify(message, level)
  if M.opts and M.opts.notifications == false then
    return
  end

  vim.schedule(function()
    vim.notify(message, level or vim.log.levels.INFO, { title = "Avante OpenAI Compat" })
  end)
end

local function read_file(path)
  local ok, lines = pcall(vim.fn.readfile, path)
  if not ok then
    return nil
  end

  return table.concat(lines, "\n")
end

local function write_file(path, content)
  vim.fn.mkdir(vim.fn.fnamemodify(path, ":h"), "p")
  return pcall(vim.fn.writefile, vim.split(content, "\n", { plain = true }), path)
end

local function normalize_model_entry(item)
  if type(item) == "string" then
    return {
      id = item,
      name = item,
    }
  end

  if type(item) ~= "table" or type(item.id) ~= "string" or item.id == "" then
    return nil
  end

  return {
    id = item.id,
    name = item.name or item.id,
  }
end

local function normalize_provider_entry(provider)
  if type(provider) ~= "table" then
    return nil
  end

  local endpoint = provider.endpoint or provider.baseUrl
  if type(endpoint) ~= "string" or endpoint == "" then
    return nil
  end

  local models = {}
  for _, item in ipairs(provider.models or {}) do
    local normalized = normalize_model_entry(item)
    if normalized then
      table.insert(models, normalized)
    end
  end

  if #models == 0 then
    return nil
  end

  local normalized = {
    endpoint = endpoint:gsub("/+$", ""),
    models = models,
  }

  if type(provider.api_key_env) == "string" and provider.api_key_env ~= "" then
    normalized.api_key_env = provider.api_key_env
  elseif type(provider.apiKeyEnv) == "string" and provider.apiKeyEnv ~= "" then
    normalized.api_key_env = provider.apiKeyEnv
  end

  if type(provider.api_key) == "string" and provider.api_key ~= "" then
    normalized.api_key = provider.api_key
  elseif type(provider.apiKey) == "string" and provider.apiKey ~= "" then
    normalized.api_key = provider.apiKey
  end

  return normalized
end

local function normalize_providers(providers)
  local normalized = {}

  for name, provider in pairs(providers or {}) do
    if type(name) == "string" and name ~= "" then
      local item = normalize_provider_entry(provider)
      if item then
        normalized[name] = item
      end
    end
  end

  return normalized
end

local function default_config_path()
  return vim.fn.stdpath("config") .. "/avante-openai-compat.json"
end

local function default_state_path()
  return vim.fn.stdpath("state") .. "/avante-openai-compat-model.ini"
end

local function normalize_setup_opts(opts)
  local config = vim.tbl_deep_extend("force", vim.deepcopy(defaults), opts or {})
  config.config_path = config.config_path or default_config_path()
  config.state_path = config.state_path or default_state_path()
  config.providers = normalize_providers(config.providers)
  config.avante = type(config.avante) == "table" and config.avante or {}
  config.commands = vim.tbl_deep_extend("force", vim.deepcopy(defaults.commands), config.commands or {})
  return config
end

local function load_file_config(path)
  local raw = read_file(path)
  if not raw or raw == "" then
    return {
      providers = {},
    }
  end

  local ok, decoded = pcall(vim.json.decode, raw)
  if not ok or type(decoded) ~= "table" then
    return nil, "配置文件解析失败: " .. path
  end

  return {
    default_provider = decoded.default_provider,
    default_model = decoded.default_model,
    providers = normalize_providers(decoded.providers),
  }
end

local function get_effective_config()
  local base = M.opts or normalize_setup_opts()
  local file_config, err = load_file_config(base.config_path)
  if not file_config then
    return nil, err
  end

  local merged = vim.deepcopy(base)
  merged.providers = vim.tbl_deep_extend("force", {}, file_config.providers or {}, base.providers or {})

  if type(base.default_provider) == "string" and base.default_provider ~= "" then
    merged.default_provider = base.default_provider
  else
    merged.default_provider = file_config.default_provider
  end

  if type(base.default_model) == "string" and base.default_model ~= "" then
    merged.default_model = base.default_model
  else
    merged.default_model = file_config.default_model
  end

  return merged
end

local function read_current_model(path)
  local raw = read_file(path)
  if not raw or raw == "" then
    return nil
  end

  local current = raw:match("current_model=([^\r\n]+)")
  if current and current ~= "" then
    return current
  end

  raw = raw:gsub("%s+$", "")
  if raw ~= "" then
    return raw
  end

  return nil
end

local function write_current_model(path, model)
  return write_file(path, "current_model=" .. model)
end

local function pick_first_model(config)
  local provider_names = vim.tbl_keys(config.providers or {})
  table.sort(provider_names)

  for _, provider_name in ipairs(provider_names) do
    local provider = config.providers[provider_name]
    if provider and provider.models and provider.models[1] then
      return provider_name, provider.models[1].id
    end
  end

  return nil
end

local function resolve_selected_model(config)
  local current = read_current_model(config.state_path)
  if type(current) == "string" and current ~= "" then
    local provider_name, model_id = current:match("^([^/]+)/(.+)$")
    if provider_name and model_id then
      return provider_name, model_id, current
    end
  end

  if type(config.default_provider) == "string" and config.default_provider ~= "" then
    local provider = config.providers[config.default_provider]
    if provider and provider.models then
      if type(config.default_model) == "string" and config.default_model ~= "" then
        return config.default_provider, config.default_model, config.default_provider .. "/" .. config.default_model
      end

      if provider.models[1] then
        return config.default_provider, provider.models[1].id, config.default_provider .. "/" .. provider.models[1].id
      end
    end
  end

  local provider_name, model_id = pick_first_model(config)
  if provider_name and model_id then
    return provider_name, model_id, provider_name .. "/" .. model_id
  end

  return nil
end

function M.resolve_current_model()
  local config, config_err = get_effective_config()
  if not config then
    return nil, config_err
  end

  local provider_name, model_id, current = resolve_selected_model(config)
  if not provider_name or not model_id then
    return nil, "没有可用模型，请先运行 :" .. config.commands.bootstrap .. " 或配置 " .. config.config_path
  end

  local provider = config.providers[provider_name]
  if type(provider) ~= "table" then
    return nil, "provider 不存在: " .. provider_name
  end

  local model_name = model_id
  for _, item in ipairs(provider.models or {}) do
    if item.id == model_id then
      model_name = item.name or item.id
      break
    end
  end

  local api_key_name = provider.api_key_env

  if type(provider.api_key) == "string" and provider.api_key ~= "" then
    vim.env[config.scoped_api_env] = provider.api_key
    api_key_name = config.scoped_api_env
  elseif type(api_key_name) == "string" and api_key_name ~= "" then
    api_key_name = api_key_name
  else
    api_key_name = config.scoped_api_env
  end

  return {
    current = current,
    provider = provider_name,
    model = model_id,
    model_name = model_name,
    endpoint = provider.endpoint,
    api_key_name = api_key_name,
    config = config,
  }
end

function M.list_models()
  local config, config_err = get_effective_config()
  if not config then
    return nil, config_err
  end

  local items = {}
  local current = read_current_model(config.state_path)

  for provider_name, provider in pairs(config.providers or {}) do
    for _, model in ipairs(provider.models or {}) do
      table.insert(items, {
        value = string.format("%s/%s", provider_name, model.id),
        name = model.name or model.id,
        endpoint = provider.endpoint,
        is_current = current == string.format("%s/%s", provider_name, model.id),
      })
    end
  end

  table.sort(items, function(left, right)
    return left.value < right.value
  end)

  return items, config
end

function M.build_provider_spec(state)
  return {
    __inherited_from = state.config.avante_provider_base,
    endpoint = state.endpoint,
    model = state.model,
    api_key_name = state.api_key_name,
  }
end

local function build_fallback_state(config)
  return {
    current = config.avante_provider_base .. "/gpt-4o-mini",
    provider = config.avante_provider_base,
    model = "gpt-4o-mini",
    endpoint = "https://api.openai.com/v1",
    api_key_name = config.scoped_api_env,
    config = config,
  }
end

function M.build_setup_opts()
  local config, config_err = get_effective_config()
  if not config then
    local fallback_config = M.opts or normalize_setup_opts()
    notify(config_err, vim.log.levels.WARN)
    local fallback = build_fallback_state(fallback_config)
    local avante_opts = vim.deepcopy(fallback_config.avante)
    avante_opts.provider = fallback_config.avante_provider_name
    avante_opts.mode = fallback_config.avante_mode
    avante_opts.providers = vim.tbl_deep_extend("force", avante_opts.providers or {}, {
      [fallback_config.avante_provider_name] = M.build_provider_spec(fallback),
    })
    return avante_opts
  end

  local state, err = M.resolve_current_model()
  if not state then
    notify(err, vim.log.levels.WARN)
    local fallback = build_fallback_state(config)
    local avante_opts = vim.deepcopy(config.avante)
    avante_opts.provider = config.avante_provider_name
    avante_opts.mode = config.avante_mode
    avante_opts.providers = vim.tbl_deep_extend("force", avante_opts.providers or {}, {
      [config.avante_provider_name] = M.build_provider_spec(fallback),
    })
    return avante_opts
  end

  M.last_synced_model = state.current

  local avante_opts = vim.deepcopy(config.avante)
  avante_opts.provider = config.avante_provider_name
  avante_opts.mode = config.avante_mode
  avante_opts.providers = vim.tbl_deep_extend("force", avante_opts.providers or {}, {
    [config.avante_provider_name] = M.build_provider_spec(state),
  })
  return avante_opts
end

function M.sync(opts)
  opts = opts or {}

  local state, err = M.resolve_current_model()
  if not state then
    if not opts.silent then
      notify("同步失败: " .. err, vim.log.levels.ERROR)
    end
    return false, err
  end

  local ok, config = pcall(require, "avante.config")
  if ok and type(config.override) == "function" then
    local override_ok, override_err = pcall(config.override, {
      provider = state.config.avante_provider_name,
      providers = {
        [state.config.avante_provider_name] = M.build_provider_spec(state),
      },
    })

    if not override_ok then
      if not opts.silent then
        notify("Avante 配置覆盖失败: " .. tostring(override_err), vim.log.levels.ERROR)
      end
      return false, tostring(override_err)
    end
  end

  M.last_synced_model = state.current

  if not opts.silent then
    notify("已同步到 " .. state.current)
  end

  return true, state
end

function M.maybe_sync()
  if not (M.opts and M.opts.auto_sync) then
    return
  end

  local state = M.resolve_current_model()
  if type(state) ~= "table" then
    return
  end

  if state.current == M.last_synced_model then
    return
  end

  local ok = M.sync({ silent = true })
  if ok then
    notify("检测到模型变化，已同步到 " .. state.current)
  end
end

local function complete_avante_ask_args(prefix)
  local candidates = {}

  for _, position in ipairs({ "left", "right", "top", "bottom" }) do
    table.insert(candidates, "position=" .. position)
  end

  local ok, path = pcall(require, "avante.path")
  if ok and path.list_projects then
    for _, project in ipairs(path.list_projects()) do
      if project.root and project.root ~= "" then
        table.insert(candidates, "project_root=" .. project.root)
      end
    end
  end

  return vim.tbl_filter(function(candidate)
    return vim.startswith(candidate, prefix)
  end, candidates)
end

local function run_avante_ask_new(opts)
  pcall(function()
    require("avante_lib").load()
  end)

  local ok, utils = pcall(require, "avante.utils")
  if not ok then
    notify("Avante utils 未加载，无法创建新会话", vim.log.levels.ERROR)
    return
  end

  local parsed_args, question = utils.parse_args(opts.fargs or {}, {
    collect_remaining = true,
    boolean_keys = { "ask" },
  })

  local args = {
    new_chat = true,
    question = question or nil,
    project_root = parsed_args.project_root,
    ask = parsed_args.ask,
    win = {},
  }

  if parsed_args.position then
    args.win.position = parsed_args.position
  end

  require("avante.api").ask(args)
end

local function write_config_file(path, decoded)
  local ok, encoded = pcall(vim.json.encode, decoded)
  if not ok then
    return false, tostring(encoded)
  end

  return write_file(path, encoded)
end

local function build_template(provider_name, endpoint, model_id, model_name, auth)
  local provider = {
    endpoint = endpoint,
    models = {
      {
        id = model_id,
        name = model_name,
      },
    },
  }

  if auth.kind == "env" then
    provider.api_key_env = auth.value
  else
    provider.api_key = auth.value
  end

  return {
    default_provider = provider_name,
    default_model = model_id,
    providers = {
      [provider_name] = provider,
    },
  }
end

local function create_template_if_missing()
  local config = M.opts or normalize_setup_opts()
  if read_file(config.config_path) then
    return true
  end

  local template = build_template(
    "openai",
    "https://api.openai.com/v1",
    "gpt-4o-mini",
    "GPT-4o Mini",
    { kind = "env", value = "OPENAI_API_KEY" }
  )

  local ok, err = write_config_file(config.config_path, template)
  if not ok then
    notify("创建模板失败: " .. tostring(err), vim.log.levels.ERROR)
    return false
  end

  return true
end

local function open_config_file()
  if not create_template_if_missing() then
    return
  end

  local config = M.opts or normalize_setup_opts()
  vim.cmd("edit " .. vim.fn.fnameescape(config.config_path))
end

local function input_text(opts, on_confirm)
  vim.ui.input(opts, function(value)
    if value == nil then
      notify("已取消配置")
      return
    end

    on_confirm(vim.trim(value))
  end)
end

local function bootstrap_auth(existing_provider, on_done)
  vim.ui.select({
    {
      label = "Environment variable",
      kind = "env",
    },
    {
      label = "Store API key in config",
      kind = "literal",
    },
  }, {
    prompt = "Choose API key source",
    format_item = function(item)
      return item.label
    end,
  }, function(choice)
    if not choice then
      notify("已取消配置")
      return
    end

    if choice.kind == "env" then
      input_text({
        prompt = "Env var name: ",
        default = existing_provider and existing_provider.api_key_env or "OPENAI_API_KEY",
      }, function(value)
        if value == "" then
          notify("环境变量名不能为空", vim.log.levels.ERROR)
          return
        end

        on_done({
          kind = "env",
          value = value,
        })
      end)
      return
    end

    input_text({
      prompt = "API key (may be visible in some UIs): ",
      default = existing_provider and existing_provider.api_key or "",
    }, function(value)
      if value == "" then
        notify("API key 不能为空", vim.log.levels.ERROR)
        return
      end

      on_done({
        kind = "literal",
        value = value,
      })
    end)
  end)
end

function M.bootstrap()
  local config, config_err = get_effective_config()
  if not config then
    notify(config_err, vim.log.levels.ERROR)
    return
  end

  local current_provider_name, current_model_id = resolve_selected_model(config)
  local current_provider = current_provider_name and config.providers[current_provider_name] or nil

  input_text({
    prompt = "Provider name: ",
    default = current_provider_name or config.default_provider or "openai",
  }, function(provider_name)
    if provider_name == "" then
      notify("Provider name 不能为空", vim.log.levels.ERROR)
      return
    end

    input_text({
      prompt = "Endpoint: ",
      default = current_provider and current_provider.endpoint or "https://api.openai.com/v1",
    }, function(endpoint)
      if endpoint == "" then
        notify("Endpoint 不能为空", vim.log.levels.ERROR)
        return
      end

      input_text({
        prompt = "Model id: ",
        default = current_model_id or config.default_model or "gpt-4o-mini",
      }, function(model_id)
        if model_id == "" then
          notify("Model id 不能为空", vim.log.levels.ERROR)
          return
        end

        input_text({
          prompt = "Model label: ",
          default = model_id,
        }, function(model_name)
          if model_name == "" then
            model_name = model_id
          end

          bootstrap_auth(current_provider, function(auth)
            local file_config, err = load_file_config(config.config_path)
            if not file_config then
              notify(err, vim.log.levels.ERROR)
              return
            end

            local saved = build_template(provider_name, endpoint, model_id, model_name, auth)
            saved.providers = vim.tbl_deep_extend("force", file_config.providers or {}, saved.providers or {})

            local ok, write_err = write_config_file(config.config_path, saved)
            if not ok then
              notify("写入配置失败: " .. tostring(write_err), vim.log.levels.ERROR)
              return
            end

            local state_ok, state_err = write_current_model(config.state_path, provider_name .. "/" .. model_id)
            if not state_ok then
              notify("写入当前模型失败: " .. tostring(state_err), vim.log.levels.ERROR)
              return
            end

            M.sync()
            notify("配置已保存到 " .. config.config_path)
          end)
        end)
      end)
    end)
  end)
end

function M.pick_model()
  local items, config_or_err = M.list_models()
  if not items then
    notify("读取模型列表失败: " .. config_or_err, vim.log.levels.ERROR)
    return
  end

  local config = config_or_err
  if #items == 0 then
    notify("没有可选模型，请先运行 :" .. config.commands.bootstrap, vim.log.levels.WARN)
    return
  end

  vim.ui.select(items, {
    prompt = "Select model for Avante",
    format_item = function(item)
      local label = item.value
      if item.name ~= item.value then
        label = label .. "  # " .. item.name
      end
      if item.is_current then
        label = "* " .. label
      end
      return label
    end,
  }, function(choice)
    if not choice then
      return
    end

    local ok, err = write_current_model(config.state_path, choice.value)
    if not ok then
      notify("写入当前模型失败: " .. tostring(err), vim.log.levels.ERROR)
      return
    end

    M.sync()
  end)
end

function M.show_current_model()
  local state, err = M.resolve_current_model()
  if not state then
    notify("读取当前模型失败: " .. err, vim.log.levels.ERROR)
    return
  end

  notify("当前模型: " .. state.current .. " -> " .. state.endpoint)
end

local function complete_model_values(prefix)
  local items = M.list_models()
  if type(items) ~= "table" then
    return {}
  end

  local values = {}
  for _, item in ipairs(items) do
    if vim.startswith(item.value, prefix) then
      table.insert(values, item.value)
    end
  end
  return values
end

local function use_model(opts)
  local value = opts.args and vim.trim(opts.args) or ""
  if value == "" then
    notify("用法: :AvanteCompatUse provider/model", vim.log.levels.ERROR)
    return
  end

  local config, config_err = get_effective_config()
  if not config then
    notify(config_err, vim.log.levels.ERROR)
    return
  end

  local ok, err = write_current_model(config.state_path, value)
  if not ok then
    notify("写入当前模型失败: " .. tostring(err), vim.log.levels.ERROR)
    return
  end

  M.sync()
end

function M.setup_commands()
  if M.did_setup then
    return
  end

  M.did_setup = true

  pcall(function()
    require("avante_lib").load()
  end)

  local commands = M.opts.commands

  vim.api.nvim_create_user_command(commands.sync, function()
    M.sync()
  end, { desc = "Sync Avante provider config" })

  vim.api.nvim_create_user_command(commands.models, function()
    M.pick_model()
  end, { desc = "Pick a configured model for Avante" })

  vim.api.nvim_create_user_command(commands.current, function()
    M.show_current_model()
  end, { desc = "Show current Avante model" })

  vim.api.nvim_create_user_command(commands.bootstrap, function()
    M.bootstrap()
  end, { desc = "Create or update Avante provider config" })

  vim.api.nvim_create_user_command(commands.edit_config, function()
    open_config_file()
  end, { desc = "Open the Avante provider config file" })

  vim.api.nvim_create_user_command("AvanteCompatUse", use_model, {
    desc = "Switch current provider/model",
    nargs = 1,
    complete = function(arg_lead)
      return complete_model_values(arg_lead)
    end,
  })

  vim.api.nvim_create_user_command(commands.ask_new, run_avante_ask_new, {
    desc = "Create a new Avante ask session",
    nargs = "*",
    complete = function(arg_lead)
      return complete_avante_ask_args(arg_lead)
    end,
  })

  local group = vim.api.nvim_create_augroup("AvanteOpenAICompat", { clear = true })
  vim.api.nvim_create_autocmd({ "FocusGained", "VimResume" }, {
    group = group,
    callback = function()
      M.maybe_sync()
    end,
  })
end

function M.setup(opts)
  M.opts = normalize_setup_opts(opts)

  local ok, avante = pcall(require, "avante")
  if not ok then
    notify("未找到 avante.nvim，请确认 Lazy 依赖已安装", vim.log.levels.ERROR)
    return
  end

  avante.setup(M.build_setup_opts())
  M.setup_commands()
end

return M
