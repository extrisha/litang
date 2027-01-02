window.LitangRelease = {
  version: '1.1.1',
  versionCode: 116,
  hostApi: 10,
  schemaVersion: 2,
  repoUrl: 'https://github.com/extrisha/litang',
  releasesUrl: 'https://github.com/extrisha/litang/releases/latest',
  highlights: [
    '课表/考试与作业 DDL 日历同步完全分离：支持分别绑定目标日历、独立静默同步、分类/全量 .ics 导出、自定义默认提醒与批量应用，并保护外部修改的提醒与个人笔记。',
    '客户端图标全库统一迁移至与官网同源的 Phosphor Icons 双态体系，拍平嵌套卡片与冗余左彩条，去掉入口卡彩色边框，统一设置/关于页同组图标配色并清理扩展页重复入口。',
    '桌面端同步启用跟手按压柔光与内容内收反馈，交互手感与移动端对齐。',
  ],
  platforms: {
    android: {
      label: 'Android',
      hint: '下载 APK 并在设备上按系统提示安装，建议安装前核对 SHA-256 摘要。',
      packages: [
        {
          name: 'Android 安装包 (APK)',
          filename: 'app-release.apk',
          primaryUrl: 'https://dl.sawayaka516.top/1.1.1/app-release.apk',
          primaryLabel: '镜像加速下载',
          mirrorUrl: 'https://github.com/extrisha/litang/releases/download/1.1.1/app-release.apk',
          mirrorLabel: 'GitHub Releases',
          sha256: 'baf4e7f5836f4da539295d556963d9c42ec2950da4b3d796b0ec02bf7146de09',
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
          primaryUrl: 'https://dl.sawayaka516.top/1.1.1/litang-windows-x64-setup.exe',
          primaryLabel: '镜像加速下载',
          mirrorUrl: 'https://github.com/extrisha/litang/releases/download/1.1.1/litang-windows-x64-setup.exe',
          mirrorLabel: 'GitHub Releases',
          sha256: '6544d0127cedadf1fb2851b61329f3ef8ff46e5cbb8c7c977f3a1d2fcb6bde69',
        },
        {
          name: 'Windows 便携包 (Portable ZIP)',
          filename: 'litang-windows-x64-portable.zip',
          primaryUrl: 'https://dl.sawayaka516.top/1.1.1/litang-windows-x64-portable.zip',
          primaryLabel: '镜像加速下载',
          mirrorUrl: 'https://github.com/extrisha/litang/releases/download/1.1.1/litang-windows-x64-portable.zip',
          mirrorLabel: 'GitHub Releases',
          sha256: '63d47eeacff1a4f0bacda7de6ad0bbf9cdac7cb1351177ca96073d0529fd84e2',
        },
      ],
    },
  },
};
