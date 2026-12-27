# Файлы для `scripts/check-ffmpeg.sh`

Семь маленьких файлов, на которых проверяется собранный ffmpeg: читает ли он форматы, с которыми работает приложение, и той ли длины получается звук. Звук — синус 440 Гц: секунда тона, секунда тишины, секунда тона. Записей настоящих книг здесь нет.

Сделаны один раз, 2026-12-27, программами из Homebrew: ffmpeg 9.1 и `cwebp`. Команды — из этой папки, `tone.wav` первым:

```bash
ffmpeg -f lavfi -i "aevalsrc=if(between(t\,1\,2)\,0\,0.25*sin(2*PI*440*t)):s=44100:d=3" -c:a pcm_s16le tone.wav
ffmpeg -i tone.wav -c:a flac tone.flac
ffmpeg -i tone.wav -c:a libmp3lame -b:a 64k tone.mp3
ffmpeg -i tone.wav -c:a aac -b:a 64k tone.m4a
ffmpeg -i tone.wav -c:a libvorbis -q:a 3 tone.ogg
ffmpeg -i tone.wav -c:a libopus -b:a 32k tone.opus
ffmpeg -f lavfi -i color=c=0x336699:s=64x48 -frames:v 1 cover.png
cwebp -lossless cover.png -o cover.webp && rm cover.png
```

Каждый звуковой файл после декодирования длится ровно 3000 мс; это число записано в `check-ffmpeg.sh` как `length_ms`. Если файлы сделаны заново с другой длиной, его меняют вместе с ними.
