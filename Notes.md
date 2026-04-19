# Notes

### Setup

```bash
sudo xcode-select --switch "/Volumes/Samsung T5/Apps Installed (To Free Space)/Xcode.app/Contents/Developer"
xcodebuild -version
```

→ Fix UserData

```bash
# remove broken UserData symlink
rm "/Users/ahmed/Library/Developer/Xcode/UserData"

# recreate local UserData folder
mkdir -p "/Users/ahmed/Library/Developer/Xcode/UserData/Provisioning Profiles"

# clear derived data for this project
rm -rf "/Users/ahmed/Library/Developer/Xcode/DerivedData/Chanllenge_1-"*

```

1. Go to

   Xcode -> Settings -> Accounts:

   - remove and re-add Apple ID
   - Manage Certificates... -> ensure Apple Development exists
   - click Download Manual Profiles

2. In target Signing:

   ![](https://images.iimg.live/images/stellar-shot-5945.webp)

   - Automatically manage signing ON
   - Team selected
   - bundle id unique (e.g. [com.ahmed.chanllenge1.v5](app://-/index.html#))

3. Product -> Clean Build Folder, then Cmd + R.

→ Verify profiles now exist:

```bash
ls -la "/Users/ahmed/Library/Developer/Xcode/UserData/Provisioning Profiles"
```

→ if you encounter errors: 

Product Menu → Clean Build Folder Immediately 

→ ⌘ + B for Build 

→ ⌘ + R for Run

---

## 🔨 Build vs ▶ Run in Xcode

1️⃣ Build (⌘ + B)

**What it does:**

- Compiles your Swift code
- Links frameworks
- Generates the `.app` bundle
- Checks for errors
- Produces a build in DerivedData

**What it does NOT do:**

- Does NOT install on device
- Does NOT launch the app
- Does NOT touch your iPhone

Think of it like:

> “Prepare the app and make sure it compiles.”

It just creates the app package locally.

2️⃣ Run (⌘ + R)

**Run = Build + Install + Launch**

When you press Run:

1. It builds the project
2. Installs it on:
   - Simulator OR
   - Your connected iPhone
3. Launches it automatically

So:

> ✅ Run is what installs the app on your iPhone.

---

