const {packager} = require('@electron/packager');
const {execFileSync} = require('node:child_process');
const path = require('node:path');
const {devDependencies} = require('./package.json');

const [platform = process.platform, arch = process.arch] = process.argv.slice(2);
if (!['darwin', 'win32'].includes(platform) ||
    !['x64', 'arm64', ...(platform === 'darwin' ? ['universal'] : [])].includes(arch)) {
  throw new Error('Use npm run package -- <darwin|win32> <x64|arm64|universal (macOS only)>.');
}

const options = {
  dir: __dirname,
  out: path.join(__dirname, '..', 'release'),
  name: 'Vanish Cam',
  executableName: 'vanish-cam',
  appBundleId: 'local.vanishcam.portable',
  platform, arch,
  electronVersion: devDependencies.electron,
  ignore: [/^\/node_modules(?:\/|$)/, /^\/package(?:-lock\.json|\.cjs)$/],
  asar: true,
  overwrite: true,
  appCopyright: 'Vanish Cam',
  extendInfo: {
    NSCameraUsageDescription: 'Vanish Cam uses your webcam to add teleport effects to its local virtual camera feed.',
  },
};

packager(options).then((folders) => {
  for (const folder of folders) {
    if (platform === 'darwin' && process.platform === 'darwin') {
      const appPath = path.join(folder, 'Vanish Cam.app');
      execFileSync('codesign', ['--force', '--deep', '--sign', '-', appPath], {stdio: 'inherit'});
    }
    console.log(folder);
  }
}).catch((error) => {
  console.error(error.message);
  process.exitCode = 1;
});
