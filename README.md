# SSH File Explorer

<img src="examples/sshshowcase.png"/>

A small Flutter project for browsing files over SFTP. You can look through
photos and videos on a remote machine, edit text files, and open a shell without
leaving the app.

## Running it

Use Flutter stable with Dart `^3.13.2`. The [build workflow](.github/workflows/main.yml)
covers Android, Linux, and Windows.

```sh
flutter pub get
flutter run
```

On Linux, install `mpv` for video playback, `ffmpeg` for video thumbnails, and
a Secret Service keyring for saved credentials. The workflow lists the Ubuntu
build dependencies. Windows also uses `ffmpeg` for video thumbnails.

## Notes

- Connect by hostname or IP, or use mDNS to find servers advertising `_ssh._tcp`.
  The file browser needs SFTP. The terminal needs shell access.
- You can use a password or generate an Ed25519 key pair in the app. Add the
  public key to the remote account's `~/.ssh/authorized_keys`. Saved server
  profiles remember the key selection but don't store passwords.
- Audio and video stream over SFTP through a loopback HTTP server. Light
  previews are the default on Android. The preview menu also has full previews
  and an icons-only option.
- Swipe left or right in the media viewer to move between files, or tap a
  filename in the bottom strip. Zoom out of a photo before swiping to another.
- Android downloads go to the public **Downloads** folder. Android 9 and older
  ask for storage permission when needed.
- The editor handles UTF-8 files up to 2 MiB. Saving replaces the original by
  renaming a temporary file in the same directory. This requires directory
  write access and can change ownership, ACLs, and hard links.
- The interface supports English and Brazilian Portuguese.

## Development

SSH, SFTP and streaming run in one long-lived Dart isolate per connection.
To compare UI performance without the worker, run
`flutter run --profile --dart-define=SSH_WORKER=false`.

Run `flutter test` for the regular tests. The optional SSH tests start a
temporary loopback server using Python and AsyncSSH. In a Python virtual
environment, run the following from the project root.

```sh
python3 -m pip install 'asyncssh>=2.21,<3'
SSH_FIXTURE=1 flutter test test/ssh_test.dart
```

[MIT license](LICENSE)
