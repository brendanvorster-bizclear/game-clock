# Game Clock

Daily game timer with a parent view, a weekly leaderboard and remote locks.

- App: open the GitHub Pages link on each phone and add it to the Home Screen.
- Data: Firebase Realtime Database `game-clock-e0a8c`. Rules let each player start and stop only his own clock, using server time. Only the parent account can lock, unlock or change limits.
- `agents/windows`: run `Install-GameClock.ps1` as administrator on a player's PC.
- `agents/mac`: run `sudo bash install-mac.sh <player> <parent account>` on a player's Mac.
