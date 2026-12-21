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

or a writing series, which gets its own page in the sidebar:

- `Gradle to the Grave`
- `AI for the Rest of Us`
- `Stream of Kasso-ness`

CI enforces these rules on every pull request with `scripts/check_front_matter.rb`; run `ruby scripts/check_front_matter.rb` to check locally.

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
