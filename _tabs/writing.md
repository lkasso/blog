---
title: Writing
icon: fas fa-pen-nib
order: 1
---

<!--
  One sidebar entry for all three writing series, rather than one tab each:
  the series names are long, and Chirpy upper-cases and wraps tab labels, so
  three of them looked out of place next to Home / About / Portfolio.

  Each `##` heading gets a kramdown id (gradle-to-the-grave, ...) that doubles
  as the slug the home page filter uses, so /writing/#gradle-to-the-grave
  lands on that section. The category="..." string must match the posts'
  category exactly, case included.
-->

## Gradle to the Grave

How Gradle actually works, and what breaks when it meets a real enterprise build. Notes from documenting it full time.

{% include series-posts.html category="Gradle to the Grave" %}

## AI for the Rest of Us

AI workflows that hold up in day-to-day use, written for people who build and document software rather than for people selling models.

{% include series-posts.html category="AI for the Rest of Us" %}

## Stream of Kasso-ness

Whatever I am thinking about that does not belong to a job. Essays, opinions, and the occasional rant.

{% include series-posts.html category="Stream of Kasso-ness" %}
