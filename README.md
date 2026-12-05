# Deskpet 🐈

A native macOS menu-bar app that gives you a cat that lives on your desktop. Built with Swift, AppKit and Core Animation. It's a sibling of [Snowfall](https://github.com/rupam2001/snowfall), [Leaffall](https://github.com/rupam2001/leaffall) and [Rainfall](https://github.com/rupam2001/rainfall).

- The cat walks along the bottom of the screen and along the **tops of your windows**. It **jumps** between windows, **climbs** up their sides and hops back down to the floor.
- Windows carry it: move a window and the cat rides along. Yank it away quickly, or cover the spot it's sitting on, and the cat falls off (and lands on its feet).
- A little **house** sits half tucked into a bottom corner. The cat wanders home now and then to hide or nap, then comes back out.
- **Knock on the house** by clicking it. The cat might come out curious or happy, or angry, hissing with its back arched. It might also stay asleep inside, or refuse to come out. Knocking again and again makes it grumpier.
- It has moods and does its own thing: naps, grooms, stretches, yawns, sometimes runs instead of walking, gets the zoomies, and meows. Little speech bubbles show how it feels (❤️ 💢 ❓ ❗ 💤).
- **Wiggle the cursor near it** and it plays: it chases after the cursor, pounces when you hold it just above, runs circles around it, or spins after its own tail.
- **Click to pet** it (hearts and purring). Pet it too much and it might swat you. **Drag to pick it up** by the scruff and drop or toss it anywhere.
- **Talk to it** (optional, off by default): turn on **Listen for Voice Commands** and start every command with your cat's name. "Mochi!" makes it look up and mew. "Mochi, come here" brings it to the cursor and keeps it following as you move (even across windows). "Mochi, go back" sends it home. It also knows sit, sleep, play, jump, good kitty, no, and treat. It perks up with a 👂 the moment it hears its name, and a small "heard" label confirms what it understood. Being a cat, it sometimes ignores you.
- **Reminders**: ask Mochi to remind you of something, and when the time comes Mochi runs to your cursor, holds up a note with your message, and keeps **hopping, swatting and meowing for your attention until you pet the cat**. Set one from **Reminders → Add Reminder…**, or by voice: "Mochi, remind me in ten minutes to drink water" / "Mochi, remind me at 5:30 pm to call mom". Reminders are saved, so one that came due while the app was closed still goes off when it opens. Mochi won't take two reminders for the same minute: the later one is refused. Delete reminders from **Reminders** in the menu.
- **Speech bubbles** (optional, off by default): turn on **Speech Bubbles** and Mochi says things out loud in little bubbles ("Coming!", "Who's there?", "Five more minutes…") instead of only showing emoji. **Make Mochi Say…** lets you type anything for it to say.
- **Treats**: drop a fish at the cursor with ⌃⌥⌘T and the cat goes for it, even if it lands on top of a window.
- Choose from 12 breeds: Orange Tabby, Black Cat, Tuxedo, Siamese, Calico, Persian, Maine Coon, Scottish Fold, British Shorthair, Bengal, Russian Blue and Sphynx. Each has its own coat, ears, eyes and build, and you can change the fur color too.
- All sounds (meows, purring, hissing, knocks) are synthesised, so there are no audio files. They're off by default: turn on **Sounds** in the menu, and use the volume slider there.
- Except for the cat and the house, everything lets clicks through, so your Mac works normally.

Dogs and parrots are planned. The app is built so that new kinds of pets can be added.

Free, with no ads or tracking. If you enjoy it, you can **[☕ buy me a coffee](https://rjdas.com/coffee?app=deskpet)**. There's also a link in the app's menu.

## Download

**[⬇ Download Deskpet.dmg](https://github.com/rupam2001/deskpet/releases/latest/download/Deskpet.dmg)**: works on Apple Silicon and Intel Macs, macOS 13 or later.

1. Open the downloaded `Deskpet.dmg` and drag **Deskpet** into **Applications**.
2. Open **Deskpet** from Applications. A 🐈 icon appears in your menu bar, and the cat comes out of its house.

**The first launch shows a security warning.** Deskpet is free and open source, but it isn't signed with a paid Apple Developer ID, so macOS says it "cannot be verified". It's a one-time step:

1. Open Deskpet once and click **Done** (or **OK**) on the warning.
2. Go to **System Settings → Privacy & Security**, scroll to the *Security* section, and click **Open Anyway** next to "Deskpet was blocked".
3. Confirm with your password or Touch ID, and click **Open**.

Or, in Terminal: `xattr -dr com.apple.quarantine /Applications/Deskpet.app`

## Build from source

Requires Xcode or the command-line tools (`xcode-select --install`).

```sh
git clone https://github.com/rupam2001/deskpet.git
cd deskpet
./scripts/install.sh      # builds, copies Deskpet.app into /Applications and launches it
```

Or `./scripts/build-app.sh` to just create `build/Deskpet.app`, and `./scripts/make-dmg.sh` for a DMG.

To start it at login: **System Settings → General → Login Items & Extensions → +**, then choose `/Applications/Deskpet.app`.

**Permissions:** none by default. Deskpet doesn't need Accessibility, Input Monitoring or Screen Recording access. Voice commands, if you turn them on, ask for Microphone and Speech Recognition access. Speech is recognised **on your Mac only** (Deskpet refuses to use server-based recognition), nothing is recorded, and the orange microphone dot shows while it's listening. It reads the cursor position, reads window positions (never their contents), and uses standard global hot keys. Nothing is collected and it never connects to the internet.

**Uninstall:** quit from the 🐈 menu, delete `/Applications/Deskpet.app`, and optionally run `defaults delete com.macthemes.deskpet`.

## Keyboard shortcuts

| Shortcut | Action |
|---|---|
| **⌃⌥⌘T** | Drop a treat at the cursor |
| **⌃⌥⌘M** | Call the cat over to the cursor |
| **⌃⌥⌘H** | Send the cat home |
| **⌃⌥⌘P** | Pause / resume |

## Menu reference

| Menu item | What it does |
|---|---|
| *(top line)* | What your cat is up to and how it's feeling. |
| **Give a Treat 🐟** | Drops a fish somewhere on screen. Use ⌃⌥⌘T to drop it at the cursor instead. |
| **Call … Over** | The cat comes to the spot under the cursor (window tops included) and meows. |
| **Send Home** / **Knock on the House** | Sends the cat home for a nap, or knocks (same as clicking the house). |
| **Pet** | Cat. Dog and Parrot are coming soon. |
| **Breed** / **Fur Color** | 12 breeds, plus an optional fur color that replaces the breed's. |
| **Size** | Small, Medium (default) or Large. |
| **Activity** | Lazy (naps a lot), Balanced (default) or Playful. |
| **Rename…** | The name shown on the house (Mochi by default). |
| **House** | Bottom right corner (default), bottom left corner, or hidden. |
| **Click to Pet, Drag to Carry** | Turn off to make the cat ignore clicks entirely. |
| **Reminders** | **Add Reminder…**, plus the list of upcoming reminders; open one to delete it. A reminder that's going off can be stopped by petting the cat. |
| **Speech Bubbles** / **Make … Say…** | Off by default. Shows what the pet says as text bubbles; the second item makes it say whatever you type. |
| **Listen for Voice Commands** | Off by default. Every command has to start with the pet's name, so conversations and music don't set it off. **Voice Commands** lists everything it understands. |
| **Sounds** / **Volume** | Meows, purring, hissing and knocks. Off by default. |

## How it works

One click-through overlay window covers the main display. The cat is painted from scratch every frame with Core Graphics from a set of pose numbers (gait, sit, crouch, arch, tail, ears, eyes…), so every movement blends smoothly into the next and each breed is just a set of colors and proportions. Window tops come from `CGWindowListCopyWindowInfo` (no permission needed). Each top edge is cut where windows in front cover it, and a breadth-first search over the remaining ledges plans the jumps and climbs. Small, invisible panels over the cat and the house catch clicks without ever taking keyboard focus. A new species only needs a painter and its own poses.
