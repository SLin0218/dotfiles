require("mason")

local on_attach = require("nvchad.configs.lspconfig").on_attach
local on_init = require("nvchad.configs.lspconfig").on_init
local capabilities = require("nvchad.configs.lspconfig").capabilities

local java_cmds = vim.api.nvim_create_augroup("java_cmds", { clear = true })
local cache_vars = {}

-- 多模块/单模块项目根目录检测逻辑：
-- 避免 find_root 从当前子目录向上查找时，遇到子模块的 pom.xml / build.gradle 就提前返回
local function find_project_root()
  local bufname = vim.api.nvim_buf_get_name(0)
  if bufname == "" then
    return nil
  end
  local file_dir = vim.fs.dirname(bufname)
  if not file_dir then
    return nil
  end

  -- 1. 优先查找专属于项目根目录的标记文件（如 wrapper 或 Gradle 的 settings 文件）
  local root_markers = { "mvnw", "mvnw.cmd", "gradlew", "gradlew.bat", "settings.gradle", "settings.gradle.kts" }
  local root_with_wrapper = vim.fs.root(file_dir, root_markers)
  if root_with_wrapper then
    return root_with_wrapper
  end

  -- 2. 查找 git 根目录
  local git_root = vim.fs.root(file_dir, ".git")

  -- 3. 查找最外层（最顶层）的构建文件 pom.xml / build.gradle
  --    限制在 git_root 范围内（若存在），支持 monorepo 以及多模块父 pom
  local build_markers = { "pom.xml", "build.gradle", "build.gradle.kts" }
  local highest_build_root = nil

  for dir in vim.fs.parents(bufname) do
    for _, marker in ipairs(build_markers) do
      if vim.uv.fs_stat(vim.fs.joinpath(dir, marker)) then
        highest_build_root = dir
        break
      end
    end
    if git_root and dir == git_root then
      break
    end
  end

  if highest_build_root then
    return highest_build_root
  end

  return git_root or vim.fs.root(file_dir, build_markers) or vim.fn.getcwd()
end

local features = {
  -- change this to `true` to enable codelens
  codelens = false,

  -- change this to `true` if you have `nvim-dap`,
  -- `java-test` and `java-debug-adapter` installed
  debugger = false,
}

local function get_jdtls_paths()
  if cache_vars.paths then
    return cache_vars.paths
  end

  local path = {}

  path.data_dir = vim.fn.stdpath "cache" .. "/nvim-jdtls"

  local jdtls_install = vim.fn.expand("$MASON/packages/jdtls/")

  path.java_agent = jdtls_install .. "lombok.jar"
  path.launcher_jar = vim.fn.glob(jdtls_install .. "plugins/org.eclipse.equinox.launcher_*.jar")

  if vim.fn.has "mac" == 1 then
    path.platform_config = jdtls_install .. "config_mac"
  elseif vim.fn.has "unix" == 1 then
    path.platform_config = jdtls_install .. "config_linux"
  elseif vim.fn.has "win32" == 1 then
    path.platform_config = jdtls_install .. "config_win"
  end

  path.bundles = {}

  ---
  -- Include java-test bundle if present
  ---
  local java_test_path = vim.fn.expand("$MASON/packages/java-test")

  local java_test_bundle = vim.split(vim.fn.glob(java_test_path .. "/extension/server/*.jar"), "\n")

  if java_test_bundle[1] ~= "" then
    vim.list_extend(path.bundles, java_test_bundle)
  end

  ---
  -- Include java-debug-adapter bundle if present
  ---
  local java_debug_path = vim.fn.expand("$MASON/packages/java-debug-adapter")

  local java_debug_bundle =
    vim.split(vim.fn.glob(java_debug_path .. "/extension/server/com.microsoft.java.debug.plugin-*.jar"), "\n")

  if java_debug_bundle[1] ~= "" then
    vim.list_extend(path.bundles, java_debug_bundle)
  end

  ---
  -- Useful if you're starting jdtls with a Java version that's
  -- different from the one the project uses.
  ---
  path.runtimes = {}
  local java17_path = vim.env.JAVA_HOME
  if java17_path and java17_path ~= "" then
    table.insert(path.runtimes, {
      name = "JavaSE-17",
      path = java17_path,
      default = true,
    })
  end
  local java21_path = vim.env.JAVA21_HOME
  if java21_path and java21_path ~= "" then
    table.insert(path.runtimes, {
      name = "JavaSE-21",
      path = java21_path,
    })
  end

  cache_vars.paths = path

  return path
end

local function enable_codelens(bufnr)
  pcall(vim.lsp.codelens.refresh)

  vim.api.nvim_create_autocmd("BufWritePost", {
    buffer = bufnr,
    group = java_cmds,
    desc = "refresh codelens",
    callback = function()
      pcall(vim.lsp.codelens.refresh)
    end,
  })
end

local function enable_debugger(bufnr)
  require("jdtls").setup_dap { hotcodereplace = "auto" }
  require("jdtls.dap").setup_dap_main_class_configs()

  local opts = { buffer = bufnr }
  vim.keymap.set("n", "<leader>df", "<cmd>lua require('jdtls').test_class()<cr>", opts)
  vim.keymap.set("n", "<leader>dn", "<cmd>lua require('jdtls').test_nearest_method()<cr>", opts)
end

local function jdtls_on_attach(client, bufnr)
  if features.debugger then
    enable_debugger(bufnr)
  end

  if features.codelens then
    enable_codelens(bufnr)
  end

  on_attach(client, bufnr)
  -- The following mappings are based on the suggested usage of nvim-jdtls
  -- https://github.com/mfussenegger/nvim-jdtls#usage

  local opts = { buffer = bufnr }
  vim.keymap.set("n", "<A-o>", "<cmd>lua require('jdtls').organize_imports()<cr>", opts)
  vim.keymap.set("n", "crv", "<cmd>lua require('jdtls').extract_variable()<cr>", opts)
  vim.keymap.set("x", "crv", "<esc><cmd>lua require('jdtls').extract_variable(true)<cr>", opts)
  vim.keymap.set("n", "crc", "<cmd>lua require('jdtls').extract_constant()<cr>", opts)
  vim.keymap.set("x", "crc", "<esc><cmd>lua require('jdtls').extract_constant(true)<cr>", opts)
  vim.keymap.set("x", "crm", "<esc><Cmd>lua require('jdtls').extract_method(true)<cr>", opts)
end

local function jdtls_setup(_)
  local jdtls = require "jdtls"
  local root_dir = find_project_root()
  if not root_dir then
    return
  end

  local path = get_jdtls_paths()
  local project_name = vim.fs.basename(root_dir)
  local data_dir = path.data_dir .. "/" .. project_name

  if cache_vars.capabilities == nil then
    jdtls.extendedClientCapabilities.resolveAdditionalTextEditsSupport = true

    local ok_cmp, cmp_lsp = pcall(require, "cmp_nvim_lsp")
    cache_vars.capabilities =
      vim.tbl_deep_extend("force", capabilities, ok_cmp and cmp_lsp.default_capabilities() or {})
  end

  local jcmd = ""

  if vim.env.JAVA21_HOME and vim.fn.executable(vim.env.JAVA21_HOME .. "/bin/java") == 1 then
    jcmd = vim.env.JAVA21_HOME .. "/bin/java"
  else
    local os_name = vim.loop.os_uname().sysname
    if os_name == "Linux" then
      local g1 = vim.fn.glob("/usr/lib/jvm/*21*/bin/java")
      if g1 ~= "" then
        jcmd = vim.split(g1, "\n")[1]
      else
        local g2 = vim.fn.glob("/nix/store/*openjdk-21*/bin/java")
        if g2 ~= "" then
          jcmd = vim.split(g2, "\n")[1]
        end
      end
    elseif os_name == "Darwin" then
      jcmd = vim.fn.glob("/Library/Java/JavaVirtualMachines/*21*/Contents/Home/bin/java")
    end
  end

  if jcmd == "" then
    jcmd = "java"
  end

  -- The command that starts the language server
  -- See: https://github.com/eclipse/eclipse.jdt.ls#running-from-the-command-line
  local cmd = {
    jcmd,

    "-Declipse.application=org.eclipse.jdt.ls.core.id1",
    "-Dosgi.bundles.defaultStartLevel=4",
    "-Declipse.product=org.eclipse.jdt.ls.core.product",
    "-Dlog.protocol=false",
    "-Dlog.level=WARNING",
    "-javaagent:" .. path.java_agent,
    "-XX:+UseG1GC",
    "-XX:+UseStringDeduplication",
    "-XX:G1PeriodicGCInterval=60000",
    "-XX:MinHeapFreeRatio=15",
    "-XX:MaxHeapFreeRatio=30",
    "-XX:MaxMetaspaceSize=384m",
    "-Dsun.zip.disableMemoryMapping=true",
    "-Xms128m",
    "-Xmx1536m",
    "--add-modules=ALL-SYSTEM",
    "--add-opens",
    "java.base/java.util=ALL-UNNAMED",
    "--add-opens",
    "java.base/java.lang=ALL-UNNAMED",
    "-jar",
    path.launcher_jar,
    "-configuration",
    path.platform_config,
    "-data",
    data_dir,
  }

  local lsp_settings = {
    java = {
      -- jdt = {
      --   ls = {
      --     vmargs = "-XX:+UseParallelGC -XX:GCTimeRatio=4 -XX:AdaptiveSizePolicyWeight=90 -Dsun.zip.disableMemoryMapping=true -Xmx1G -Xms100m"
      --   }
      -- },
      eclipse = {
        downloadSources = true,
      },
      configuration = {
        updateBuildConfiguration = "interactive",
        runtimes = path.runtimes,
      },
      maven = {
        downloadSources = true,
      },
      implementationsCodeLens = {
        enabled = true,
      },
      referencesCodeLens = {
        enabled = true,
      },
      -- inlayHints = {
      --   parameterNames = {
      --     enabled = 'all' -- literals, all, none
      --   }
      -- },
      format = {
        enabled = true,
        -- settings = {
        --   profile = 'asdf'
        -- },
      },
    },
    signatureHelp = {
      enabled = true,
    },
    completion = {
      favoriteStaticMembers = {
        "org.hamcrest.MatcherAssert.assertThat",
        "org.hamcrest.Matchers.*",
        "org.hamcrest.CoreMatchers.*",
        "org.junit.jupiter.api.Assertions.*",
        "java.util.Objects.requireNonNull",
        "java.util.Objects.requireNonNullElse",
        "org.mockito.Mockito.*",
      },
    },
    contentProvider = {
      preferred = "fernflower",
    },
    extendedClientCapabilities = jdtls.extendedClientCapabilities,
    sources = {
      organizeImports = {
        starThreshold = 9999,
        staticStarThreshold = 9999,
      },
    },
    codeGeneration = {
      toString = {
        template = "${object.className}{${member.name()}=${member.value}, ${otherMembers}}",
      },
      useBlocks = true,
    },
  }

  -- This starts a new client & server,
  -- or attaches to an existing client & server depending on the `root_dir`.
  jdtls.start_or_attach {
    cmd = cmd,
    settings = lsp_settings,
    on_attach = jdtls_on_attach,
    on_init = on_init,
    capabilities = cache_vars.capabilities,
    root_dir = root_dir,
    flags = {
      allow_incremental_sync = true,
    },
    init_options = {
      bundles = path.bundles,
    },
  }

  vim.opt.tabstop = 4
  vim.opt.shiftwidth = 4
  vim.opt.expandtab = true
end

vim.api.nvim_create_autocmd("FileType", {
  group = java_cmds,
  pattern = { "java" },
  desc = "Setup jdtls",
  callback = jdtls_setup,
})
