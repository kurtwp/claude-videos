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
USB CD drive. Recommend a command-line ripping tool, give me the install
commands, and set it up to save FLAC files named Artist/Album/Track to my
NAS share at /mnt/music, with album info looked up automatically. Explain
each step in plain English for someone new to Linux.
```

**Check off what's done**

```text
Compare my cd_collection.csv with the album folders in /mnt/music and add a
Ripped column marking which ones are done.
```

> [!TIP]
> If a command gives you an error, paste the error into Claude and ask what happened and what to type next.

> [!NOTE]
> FLAC sounds exactly like the CD but takes up much more room than MP3. I only keep files for the CDs I'm keeping. The ones I sell go out the door with no copies left behind.

> [!CAUTION]
> Never paste in passwords, account numbers or your Social Security number. And double-check anything important, especially health and money. AI can be wrong.

## 📁 Files

A blank catalog spreadsheet will be added with the video.

---

[⬅ All videos](../) · [Next: The website makeover ➡](../website-makeover/)
