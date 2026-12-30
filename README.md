# Laura Blog

A Jekyll blog for `laura.kassovic.com`, using the Chirpy theme via `theme` and GitHub Pages deployment.

## Local preview

Install Ruby and Bundler, then run:

```bash
bundle install
bundle exec jekyll serve
```

Open:

```text
http://127.0.0.1:4000
```

## Writing posts

Add Markdown files in `_posts` using this filename format:

```text
YYYY-MM-DD-title-slug.md
```

Example front matter:

```yaml
---
title: "My post title"
date: 2026-05-17
description: "One sentence for link previews and the home page feed."
categories: [Gradle]
---
```

`categories:` takes exactly one value. Either an era, which puts the post on
that bar of the home page timeline:

- `Intel`, `MbientLab`, `Unit21`, `Gradle`, `Beacon`

or a writing series, which gets its own section on the Writing page:

- `Gradle to the Grave`
- `AI for the Rest of Us`
- `Stream of Kasso-ness`

CI enforces these rules on every pull request with `scripts/check_front_matter.rb`; run `ruby scripts/check_front_matter.rb` to check locally.

## Images

Put a post's images in their own folder, `assets/img/posts/<post-slug>/`, and
before committing run:

```bash
ruby scripts/optimize_images.rb assets/img/posts/<post-slug>/
```

It converts iPhone HEIC photos to JPEG, turns photos upright, shrinks
anything over 2000px on the long side, and removes the metadata, including the
GPS location where a photo was taken. CI (`scripts/check_images.rb`) fails a
pull request with an image over 1 MB or 2400px, a HEIC, or GPS data in it.

**Hero image**, shown at the top of the post, in link previews and as the
dev.to cover (not on the home page cards):

```yaml
image:
  path: /assets/img/posts/my-post/hero.jpg
  alt: What the photo shows
```

**An image in the text**, which opens full size on click:

```markdown
![What the photo shows](/assets/img/posts/my-post/bench.jpg)
_An optional caption, in italics on the next line_
```

**A gallery** of square tiles, 3 per row by default or 2 with `columns=2`
(always 2 on phones). Clicking a tile opens the photo full size, and the arrows
step through that gallery. List the photos in the front matter, under a name:

```yaml
galleries:
  workshop:
    - path: /assets/img/posts/my-post/bench.jpg
      alt: The test bench
    - path: /assets/img/posts/my-post/scope.jpg
      alt: Scope trace of the coil
```

then place it in the text:

```liquid
{% include gallery.html name="workshop" columns=2 %}
```

Setting `media_subpath: /assets/img/posts/my-post` in the front matter lets
every path above be just the filename. Every image needs alt text; the front
matter check enforces it for heroes and galleries. On dev.to a gallery becomes
its photos one after another.

## After merge

When a deploy of `main` succeeds, the **Crosspost** workflow
(`.github/workflows/crosspost.yml`) finds the posts that commit added and waits
up to 10 minutes for each to be live: listed in `/data/posts.json`, returning
HTTP 200, and present in `/feed.xml`. A post that never shows up fails the run.
Future-dated posts and `published: false` posts are skipped.

A **series** post that sets `devto_tags` also gets a **dev.to draft**, never
published: same title, description and tags, the live URL as its canonical URL,
and the series as its dev.to series. Era posts and posts without `devto_tags`
are not cross-posted. Publish the draft yourself on dev.to. A post that already
has a dev.to article with that canonical URL is skipped, so re-running is safe.
The workflow needs the `DEVTO_API_KEY` secret. All crosspost secrets live in
the **`crosspost` environment** (Settings → Environments), which only `main`
can use, not in repository secrets.

Every live **series** post is also **posted to Bluesky**, publicly and right
away: the description, then the link and up to two `devto_tags` as hashtags,
with a link card showing the title, description and hero image. A post whose
URL is already on your Bluesky is skipped, so re-running is safe. This needs
the `BLUESKY_HANDLE` and `BLUESKY_APP_PASSWORD` repository secrets (an app
password from Bluesky's settings, never the account password).

The same post goes to **X**, with the same text and no card (X makes its own
from the page). A post whose URL is among your last 10 X posts is skipped.
X charges per request: about $0.20 a post, from prepaid credits bought at
console.x.com. Secrets: `X_CLIENT_ID` and `X_CLIENT_SECRET` (the app's OAuth
2.0 client), `X_REFRESH_TOKEN` (issued with the scopes `tweet.read
tweet.write users.read offline.access`), and `X_SECRET_WRITER`, a fine-grained
GitHub token for this repository with only **Secrets** and **Environments:
read and write**. X may
replace the refresh token on every use, and the workflow saves the new one
with that token. To get the first three, or to log in again when the X step reports that
refreshing failed, run `ruby scripts/x_auth.rb` in your own terminal: it
opens X's approval page and saves them as secrets without printing them.

The refresh token lasts 6 months and X replaces it on every use, so the
**X login refresh** workflow logs in on the 1st of each month, posts nothing,
and saves the replacement. If that monthly run fails, the X login is broken:
run `ruby scripts/x_auth.rb` again.

Every live **series** post also gets a **Share issue** in this repository,
"Share: <title>". It has a checklist (the dev.to draft if there is one, a
Substack post, LinkedIn, Bluesky, X, Substack Note) and copy-ready text for
each channel, fitted to its length limit, with the count shown. Bluesky and X
are ticked off with a link when they were posted. Nothing else is posted for you.
Close the issue once it is shared. Re-runs never open a second issue for the
same post, even if the first is closed.

To re-check a post by hand (for example a future-dated one, once it is live),
run it from the Actions tab: **Crosspost → Run workflow**, with `post` set to
its path, such as `_posts/2026-09-26-eddy-currents-and-hot-metal.md`. That run
also creates the dev.to draft, Bluesky and X posts and Share issue if they are due. Or check liveness locally:

```bash
ruby scripts/verify_live.rb _posts/2026-09-26-eddy-currents-and-hot-metal.md
```

## Customize

Edit `_config.yml` for:

- site title
- tagline
- description
- social links
- avatar image
- analytics

`assets/img/social-preview.png` is still the placeholder. It is the image shown
when a link to the site is shared, so it wants a real 1200x630 graphic.
