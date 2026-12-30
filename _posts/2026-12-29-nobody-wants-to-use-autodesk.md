---
title: "Nobody wants to use Autodesk"
date: 2026-12-29
redirect_from: /ai-for-the-rest-of-us/2026/12/29/nobody-wants-to-open-autodesk.html
categories: [AI for the Rest of Us]
devto_tags: [3dbuilds, claude, 3dprinting]
description: "I gave Claude's 3D Builds three photos of my messy nightstand and, one nine-hour print later, I had a brand new custom organizer."
image:
  path: /assets/img/posts/nobody-wants-to-open-autodesk/after.jpg
  alt: "A blue 3D printed tray on a nightstand holding face cream, nasal spray, a small jar and two pill bottles"
galleries:
  brief:
    - path: /assets/img/posts/nobody-wants-to-open-autodesk/brief-above.jpg
      alt: "The nightstand items from above, with a tape measure and a ruler beside them"
    - path: /assets/img/posts/nobody-wants-to-open-autodesk/brief-front.jpg
      alt: "The same items from the front: face cream, nasal spray, a small jar, allergy pills and a tissue box, with a tape measure in front"
    - path: /assets/img/posts/nobody-wants-to-open-autodesk/brief-angle.jpg
      alt: "The same items from an angle, with the ruler on the left and the tape measure in front"
  printers:
    - path: /assets/img/posts/nobody-wants-to-open-autodesk/printer-too-big.jpg
      alt: "The 3D Builds print panel set to a Bambu A1, P1 or X1, with the organizer marked too big for this printer"
    - path: /assets/img/posts/nobody-wants-to-open-autodesk/printer-list.jpg
      alt: "The printer menu: Bambu A1, P1 or X1; Bambu A1 mini; Prusa MK4; Prusa CORE One; Creality Ender-3 or K1; Other"
  finished:
    - path: /assets/img/posts/nobody-wants-to-open-autodesk/after-above.jpg
      alt: "The blue tray from above, holding the ointment jar, creams, nasal spray and pill bottles, with the phone area empty"
    - path: /assets/img/posts/nobody-wants-to-open-autodesk/empty-tray.jpg
      alt: "The empty blue tray on a wooden table, with a phone area, a tall glasses box and five compartments"
---

I run a company that makes a [part for 3D printers](/beacon/2026/09/26/eddy-currents-and-hot-metal.html), and I have a very nice 3D printer (well, multiple actually).
You might assume that my house is full of things I have printed.
It is, but also, it is not, and the reason is CAD.

A 3D printer will make nearly anything, but you need to provide it a solid model with a number on every edge.
Producing that model means opening a piece of software from Autodesk or one of its competitors, which is a pain in the ass and takes a long time, and all I want is somewhere to put my glasses.
So I print a lot less than I would like to, and my nightstand stays a mess.

Anthropic recently put out a beta of something called [3D Builds](https://claude.com/changelog/design-3d-parts-in-claude), where you describe an object to Claude and it designs a model you can print.
My nightstand had needed organizing for a long time, so I gave it that.

## Three photos and a tape measure

I put everything on the nightstand in a group, laid a tape measure and a ruler next to it, and took pictures from above, from the front and from an angle.

{% include gallery.html name="brief" %}

Then I wrote a short prompt for a nightstand organizer.
It should be roughly 12 by 8 inches, hold my creams and my pill bottles, have a spot for the loose pills I take before bed, hold my glasses the way a cup holds pens, and fit my phone charger, for which I pasted an Amazon link.

![The prompt asking for a nightstand organizer, and Claude's reply listing three sizes it had estimated](/assets/img/posts/nobody-wants-to-open-autodesk/prompt.jpg){: w="851" h="653" }
_The prompt, and the part of the reply worth reading._

Claude came back with a design, and with a list of the things it had made up.
It had assumed the ointment jar's lid was 97 mm across and the pill bottles were 47 mm.
It also couldn't open the Amazon page, so the charger was an estimate too.

## Then I had opinions

The glasses box was too small, so I asked for a bigger one.
The edges were sharp, so I asked for chamfers (a chamfer is an edge with its corner cut off, so the tray doesn't hurt you in the dark).
I adjusted the prompt a little to get the rest to my liking.

![The finished 3D model, with the phone, cream, bottles and jar shown in place](/assets/img/posts/nobody-wants-to-open-autodesk/model.jpg){: w="1134" h="769" }
_Version six. The gap in the back left corner is for the charger's cable._

A neat and unexpected thing is that Claude 3D Builds also showed me the organizer in use, in a bedroom with a snowy window, gold garlands and better lighting than mine.

![A rendered scene of the organizer on a wooden nightstand beside a lamp and a snowy window](/assets/img/posts/nobody-wants-to-open-autodesk/render.jpg){: w="1134" h="799" }
_Not my nightstand. Maybe it's Claude's?_

It got one thing wrong.
It was working from a printer setting of 220 by 220 mm, noticed that the tray needed at least 310 by 210, and suggested I use a print shop or have the tray split into two halves.
I found it odd that the list only had a handful of printers, none of them as big as mine.
It did ask whether that was my actual printer, but mine wasn't there to pick.
My printer is a Bambu Lab H2D, and the bed has "350 × 320 × 325 mm³" printed on the front of it.
The tray fit in one piece.

{% include gallery.html name="printers" columns=2 %}

## Then the machine had an issue with the filament

When the first layer was down, I went to bed.
The print would take nine hours.

![A flat blue rectangle, the first layer of the tray, on the bed of a Bambu Lab H2D](/assets/img/posts/nobody-wants-to-open-autodesk/first-layer.jpg){: w="1600" h="1200" }
_The first layer, with the bed size helpfully labeled._

While I was asleep, the printer decided that its filament had jammed, and stopped printing.
It hadn't jammed.
The penalty for that false alarm was that the print sat there while I slept... getting cold.

A 3D print is a stack of thin plastic layers, each one melted onto the one below.
My best guess is that when it finally started again, it was laying hot plastic on a layer that had already gone cold, and the two never properly joined.
On the back left wall, the two halves came apart.

![Close-up of the tray's back left corner, showing a horizontal split where the wall has separated between layers](/assets/img/posts/nobody-wants-to-open-autodesk/split-corner.jpg){: w="1600" h="1199" }
_The vertical gap is the cable slot, and is supposed to be there. The horizontal one is not._

I don't hold this against the model too much.
The shape it gave me was printable, and it probably would have been fine if nothing had interrupted it.
I'm mostly a little mad at myself: I knew that back corner wall was a weak point but decided not to change it.

## I'm keeping it

{% include gallery.html name="finished" columns=2 %}

The jar goes in its square, the bottles go in theirs, the glasses get the tall box at the back, and the pills have a trough.
The split is at the back, where you can't really see it once the tray is on the nightstand.
I'm going to put some glue in it.
I haven't tried the charger yet.

While the design was simple, 3D Builds did a fairly good job.
It's still in beta, so I expect it to keep getting better, and I will keep using it.
I bet it's only a few months until it's good enough to replace Autodesk (or at least FreeCAD).
