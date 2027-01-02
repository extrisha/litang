window.LitangRelease = {
  version: '1.1.0',
  versionCode: 115,
  hostApi: 10,
  schemaVersion: 2,
  repoUrl: 'https://github.com/extrisha/litang',
  releasesUrl: 'https://github.com/extrisha/litang/releases/latest',
  highlights: [
    '「今日」页支持导出当前学期课表、教务考试与未完成作业 DDL 为标准 .ics 日历文件（RFC 5545 RRULE），Android 支持幂等静默同步至系统及 Google 日历。',
    '扩展宿主升级至 Host API v9/v10，支持多文件 ZIP 扩展归档、本地静态资源服务、data.calendar 13 节作息表、data:schedule 只读日程与 schedule.updated 同步事件。',
    '同步提供 Google 日历 OAuth PKCE 同步示例扩展与 v10 在线开发文档、校验打包工具。',
  ],
  platforms: {
    android: {
      label: 'Android',
      hint: '下载 APK 并在设备上按系统提示安装，建议安装前核对 SHA-256 摘要。',
      packages: [
        {
          name: 'Android 安装包 (APK)',
          filename: 'app-release.apk',
          primaryUrl: 'https://dl.sawayaka516.top/1.1.0/app-release.apk',
          primaryLabel: '镜像加速下载',
          mirrorUrl: 'https://github.com/extrisha/litang/releases/download/1.1.0/app-release.apk',
          mirrorLabel: 'GitHub Releases',
          sha256: 'b98a247c25a63245cb010c1bb5b8b153644c5f7ea91872e672840c87b995db23',
        },
      ],
    },
    windows: {
      label: 'Windows',
      hint: '提供标准安装程序与绿色便携包两种形态，均支持 Windows 10 / 11 (x64)。',
      packages: [
        {
          name: 'Windows 安装器 (Setup)',
          filename: 'litang-windows-x64-setup.exe',
          primaryUrl: 'https://dl.sawayaka516.top/1.1.0/litang-windows-x64-setup.exe',
          primaryLabel: '镜像加速下载',
          mirrorUrl: 'https://github.com/extrisha/litang/releases/download/1.1.0/litang-windows-x64-setup.exe',
          mirrorLabel: 'GitHub Releases',
          sha256: '8fc9f32f8c83681c8d7086d2301b7c0e96f23d07e7034b917d2c4d8e0ff2324c',
        },
        {
          name: 'Windows 便携包 (Portable ZIP)',
          filename: 'litang-windows-x64-portable.zip',
          primaryUrl: 'https://dl.sawayaka516.top/1.1.0/litang-windows-x64-portable.zip',
          primaryLabel: '镜像加速下载',
          mirrorUrl: 'https://github.com/extrisha/litang/releases/download/1.1.0/litang-windows-x64-portable.zip',
          mirrorLabel: 'GitHub Releases',
          sha256: '37ae570980b41f0e2998ca8787a5c5d5c5466f7869f1c2d3a94e05de6b65b46d',
        },
      ],
    },
  },
};
