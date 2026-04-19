# Automating Weekly Reinstall of iPhone Apps Built with Xcode

This guide explains a simple workflow to automatically rebuild and
reinstall your iPhone apps every 7 days when using a free Apple
Developer account.

The idea is to use a script that builds each app and installs it on your
device without opening Xcode manually.

------------------------------------------------------------------------

## Overview

Free Apple developer accounts allow:

-   Maximum **3 installed development apps**
-   Each app expires after **7 days**

Instead of reinstalling each app manually in Xcode, we automate the
process using:

-   `xcodebuild`
-   `ios-deploy`
-   A small shell script

The script performs:

    build → install → next app → install

------------------------------------------------------------------------

# Step 1 --- Install ios-deploy

Install the deployment tool globally:

``` bash
npm install -g ios-deploy
```

Verify installation:

``` bash
ios-deploy --version
```

------------------------------------------------------------------------

# Step 2 --- Organize Your App Projects

Create a folder to store your iOS projects:

    ~/iphone-apps/

Example structure:

    ~/iphone-apps/
      ghostnode/
      toolapp/
      testapp/

Each folder should contain a valid Xcode project.

------------------------------------------------------------------------

# Step 3 --- Create the Automation Script

Create a file:

    refresh-iphone-apps.sh

Script:

``` bash
#!/bin/zsh

set -e

APPS=(
"$HOME/iphone-apps/ghostnode"
"$HOME/iphone-apps/toolapp"
"$HOME/iphone-apps/testapp"
)

DEVICE="iphoneos"

for APP in "${APPS[@]}"
do
  echo "Installing $APP"

  cd "$APP"

  xcodebuild     -scheme "$(basename $APP)"     -configuration Debug     -destination 'generic/platform=iOS'     clean build

  APP_PATH=$(find build -name "*.app" -type d | head -n 1)

  ios-deploy --bundle "$APP_PATH"

done

echo "All apps reinstalled."
```

------------------------------------------------------------------------

# Step 4 --- Make the Script Executable

``` bash
chmod +x refresh-iphone-apps.sh
```

------------------------------------------------------------------------

# Step 5 --- Run the Script

Connect your iPhone and run:

``` bash
./refresh-iphone-apps.sh
```

The script will:

    Build app1 → Install
    Build app2 → Install
    Build app3 → Install

All apps will be refreshed in sequence.

------------------------------------------------------------------------

# Optional: Create a Quick Terminal Command

Add an alias in your `.zshrc`:

``` bash
alias refresh-iphone="~/scripts/refresh-iphone-apps.sh"
```

Then you can simply run:

    refresh-iphone

------------------------------------------------------------------------

# Optional: Automate Weekly

You can schedule the script with:

-   `launchd`
-   `cron`
-   Raycast script command
-   Alfred workflow

Then your apps can automatically reinstall once per week.

------------------------------------------------------------------------

# Summary

This workflow allows you to:

-   Keep all **3 app slots**
-   Avoid opening Xcode manually
-   Refresh all apps in seconds

Perfect for developers testing multiple personal apps on their own
device.
