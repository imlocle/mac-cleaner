# Install MacCleaner in the Apps Launcher

`swift run` starts MacCleaner from the project’s build folder. To open it from your Mac’s Apps launcher, first create the Mac app bundle and copy it into the Applications folder.

## 1. Create the Mac app bundle

If you have not built the app bundle yet, open the MacCleaner project in VS Code and choose **Terminal → New Terminal**. Run:

```sh
Scripts/build-app.sh
```

The script creates `dist/MacCleaner.app` inside the project. You can skip this step if that bundle already exists and you have not changed the app since it was built.

## 2. Copy MacCleaner into Applications

1. In VS Code’s file list, right-click the `dist` folder and choose **Reveal in Finder**. If that option is unavailable, use Finder’s **Go → Go to Folder** command and open the project’s `dist` folder.
2. In the Finder window, select `MacCleaner.app` and press **Command-C**.
3. Open the **Applications** folder in Finder and press **Command-V**. This copies the app into Applications and leaves the project copy in `dist`.

## 3. Open MacCleaner

On current macOS versions, click **Apps** in the Dock, or open Spotlight and choose its Apps view. Search for **MacCleaner** and click the app. On macOS versions with Launchpad, open Launchpad and search for MacCleaner. Apple’s [guide to viewing and opening apps](https://support.apple.com/guide/mac-help/open-apps-in-spotlight-mh35840/mac) explains the current Apps view.

If macOS displays a security warning the first time, Control-click `MacCleaner.app` in Applications, choose **Open**, and confirm. MacCleaner is locally built and ad-hoc signed; it is not notarized.

To keep MacCleaner in the Dock, open it, Control-click its Dock icon, then choose **Options → Keep in Dock**.

## Update the installed app

After app code changes, run `Scripts/build-app.sh` again. Copy the newly created `dist/MacCleaner.app` into Applications and choose **Replace** if Finder asks. Quit the old MacCleaner first if it is still open.
