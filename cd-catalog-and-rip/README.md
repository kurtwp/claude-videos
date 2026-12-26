<p align="center">
  <a href="https://www.youtube.com/@kurtpasewaldt"><img src="../assets/soon/cd-catalog-and-rip.svg" width="720" alt="Coming soon: I Let AI Catalog and Rip My CD Collection on Ubuntu Server"></a>
</p>

# I Let AI Catalog and Rip My CD Collection on Ubuntu Server

**Status:** Coming soon. [Subscribe](https://www.youtube.com/@kurtpasewaldt?sub_confirmation=1) to catch the premiere.

208 CDs, a phone camera and two evenings to catalog them. Then the keepers go onto my home server, so I can play them on any device in the house. What's the whole pile worth? You'll have to watch.

## 👀 What you'll see

- Logging CDs from phone photos of the back covers
- Working out which ones are originals
- Finding duplicates and favorite decades
- Finding out what the collection is worth
- Ripping the keepers to a home server running Ubuntu Server 26.04
- Getting the rest ready to sell

## 📋 Copy the prompts

**Start the catalog**

```text
These are the backs of some of my CDs. Start a spreadsheet called
cd_collection.csv with artist, album, label, catalog number and year. Tell
me about anything you can't read.
```

**Get the fun stats**

```text
Looking at my cd_collection.csv, what decade do I own the most of, which
year, which artist shows up most, and do I have any duplicates?
```

**Set up the ripping**

Change `/mnt/music` to wherever your music folder is.

```text
I want to rip my music CDs on Ubuntu Server 26.04 with no desktop. I have a
USB CD drive. Show me how to use cyanrip to save FLAC files in Artist/Album
folders on my NAS share at /mnt/music, with album info looked up
automatically. Explain each step in plain English for someone new to Linux.
```

**Check off what's done**

```text
Compare my cd_collection.csv with the album folders in /mnt/music and add a
Ripped column marking which ones are done.
```

> [!TIP]
> If a command gives you an error, paste the error into Claude and ask what happened and what to type next.

> [!CAUTION]
> Never paste in passwords, account numbers or your Social Security number. And double-check anything important, especially health and money. AI can be wrong.

## ⌨️ The ripping commands

These are for Ubuntu 26.04. The program is called [cyanrip](https://github.com/cyanreg/cyanrip). It reads the CD, looks up the album and song names on [MusicBrainz](https://musicbrainz.org), adds the cover picture and saves FLAC files.

**1. Install it**

```bash
sudo apt update
sudo apt install cyanrip
```

**2. Find your drive's offset**

Every CD drive starts reading slightly early or late, and the offset corrects for that. This shows your drive's model:

```bash
cat /sys/block/sr0/device/model
```

Look the model up in the [AccurateRip drive list](http://www.accuraterip.com/driveoffsets.htm). Mine is an LG GP65NS78 and its offset is `6`. Put your own number after `-s` in the next two steps. If you can't find it, use `0`. The CD will still rip.

**3. Look at the disc**

Go to your music folder, put a CD in, and see what cyanrip finds. This doesn't rip anything yet.

```bash
cd /mnt/music
cyanrip -d /dev/sr0 -s 6 -I
```

The same CD often has several releases. If you get a list, note the number of the one that matches yours.

**4. Rip it**

This rips release 1 and ejects the CD when it's done. Change the `1` after `-R` if you picked another release.

```bash
cyanrip -d /dev/sr0 -s 6 -R 1 -D "{album_artist}/{album}" -o flac -Q
```

You end up with a folder for the artist, a folder for the album, and a numbered file for each song. For the next CD, repeat steps 3 and 4.

### If something goes wrong

| Problem | What to do |
|---|---|
| It can't find the drive | Check the USB cable, then run `lsblk` and look for `sr0` |
| No permission to use `/dev/sr0` | Run `sudo usermod -aG cdrom $USER`, then log out and back in |
| It can't read the CD | Check that it's a music CD and the tray is closed |
| Read errors | Clean the CD and rip it again |
| Ubuntu can't find `cyanrip` | Run `sudo add-apt-repository universe`, then do step 1 again |
| Files show 0 bytes during a rip | That's normal. They fill in at the end |

> [!NOTE]
> FLAC sounds exactly like the CD but takes up much more room than MP3. I only keep files for the CDs I'm keeping. Copyright rules differ by country, and in many places you can't keep the copies after you sell or give away the CD.

## 📁 Files

A blank catalog spreadsheet will be added with the video.

---

[⬅ All videos](../) · [Next: The website makeover ➡](../website-makeover/)
