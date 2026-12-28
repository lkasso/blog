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
The workflow needs the `DEVTO_API_KEY` repository secret.

Every live **series** post also gets a **Share issue** in this repository,
"Share: <title>". It has a checklist (the dev.to draft if there is one,
LinkedIn, Bluesky, X, Substack Note) and copy-ready text for each channel,
fitted to its length limit, with the count shown. Nothing is posted for you.
Close the issue once it is shared. Re-runs never open a second issue for the
same post, even if the first is closed.

To re-check a post by hand (for example a future-dated one, once it is live),
run it from the Actions tab: **Crosspost → Run workflow**, with `post` set to
its path, such as `_posts/2026-09-26-eddy-currents-and-hot-metal.md`. That run
also creates the dev.to draft and Share issue if they are due. Or check liveness locally:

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
