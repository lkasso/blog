---
title: "Nobody wants to open Autodesk"
date: 2026-12-29
categories: [AI for the Rest of Us]
description: "I gave Claude's 3D Builds three photos of my messy nightstand. The design took 43 minutes. The print took nine hours and one false alarm."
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
  finished:
    - path: /assets/img/posts/nobody-wants-to-open-autodesk/after-above.jpg
      alt: "The blue tray from above, holding the ointment jar, creams, nasal spray and pill bottles, with the phone area empty"
    - path: /assets/img/posts/nobody-wants-to-open-autodesk/empty-tray.jpg
      alt: "The empty blue tray on a wooden table, with a phone area, a tall glasses box and five compartments"
---

I run a company that makes a [part for 3D printers](/beacon/2026/09/26/eddy-currents-and-hot-metal.html), and I have
a very nice 3D printer (well, multiple actually).
You might reasonably assume that my house is full of things I have printed.
It is, but also, it is not, and the reason is CAD.

A 3D printer will make nearly anything, but you need to provide it a solid model with a number on every edge.
Producing that model means opening a piece of software from Autodesk or one of its competitors, which is a pain in the ass, takes a long time, and is a lot to ask of a person who wants somewhere to put their glasses.
So I print a lot less than I would like to, and my nightstand stays a mess.

Anthropic recently put out a beta of something called [3D Builds](https://claude.com/changelog/design-3d-parts-in-claude), where you describe an object to Claude and it designs a model you can print.
My nightstand had needed organizing for a long time, so I gave it that.

## The whole brief was three photos and a tape measure

I put everything on the nightstand in a group, laid a tape measure and a ruler next to it, and took three pictures: one from above, one from the front, and one from an angle.

{% include gallery.html name="brief" %}

Then I typed a paragraph. The organizer should be roughly 12 by 8 inches. It should hold my creams and my pill bottles,
have a spot for the loose pills I take before bed, hold my glasses the way a cup holds pens, and fit my phone charger,
for which I helpfully pasted an Amazon link.

![The prompt asking for a nightstand organizer, and Claude's reply listing three sizes it had estimated](/assets/img/posts/nobody-wants-to-open-autodesk/prompt.jpg){: w="851" h="653" }
_The prompt, and the part of the reply worth reading twice._

It came back with a design, and with a list of the things it had made up. It had assumed the ointment jar's lid was 97 mm
across and the pill bottles were 47 mm. It had not been able to open the Amazon page at all, so the charger was an
estimate too. Would I please measure those before printing?

This is the most useful thing it did all evening. A photo with a ruler in it feels like a measurement, but the ruler is
lying on the table and the jar's lid is several inches closer to the camera, so the lid looks bigger than it is. The
model had to guess, and a tray that is confidently wrong by 3 mm is a tray your jar does not go into. Knowing which three
numbers were guesses tells you exactly where to point the calipers.

## Forty-three minutes, including my opinions

I had opinions. The glasses box was too small, so I asked for a bigger one. The edges were sharp, so I asked for chamfers
(a chamfer is an edge with its corner cut off, and it is the difference between a tray and a tray that hurts you in the
dark). I adjusted the prompt a little to get the rest to my liking.

![The finished 3D model, with the phone, cream, bottles and jar shown in place](/assets/img/posts/nobody-wants-to-open-autodesk/model.jpg){: w="1134" h="769" }
_Version six. The gap in the back left corner is for the charger's cable. It will come up again._

I sent the request at 8:33 PM. The version with every edge rounded or beveled arrived at 9:16. In between, I did not draw
a line, constrain a sketch or look up which menu contains the fillet tool. I looked at a picture of an object and said
what I did not like about it, which is a skill I already had.

It also showed me the organizer in use, in a bedroom with a snowy window, gold garlands and better lighting than mine.

![A rendered scene of the organizer on a wooden nightstand beside a lamp and a snowy window](/assets/img/posts/nobody-wants-to-open-autodesk/render.jpg){: w="1134" h="799" }
_Not my nightstand._

It got one thing wrong that a person in the room would not have. It was working from a printer setting of 220 by 220 mm,
noticed that the tray needed at least 310 by 210, and suggested I use a print shop or have the tray split into two halves.
My printer is a Bambu Lab H2D, and the bed has "350 × 320 × 325 mm³" printed on the front of it. The tray fit in one
piece.

## Then the machine had a feeling about the filament

By 10:20 PM the first layer was down, and I went to bed. The print would take nine hours.

![A flat blue rectangle, the first layer of the tray, on the bed of a Bambu Lab H2D](/assets/img/posts/nobody-wants-to-open-autodesk/first-layer.jpg){: w="1600" h="1200" }
_The first layer, with the bed size helpfully labeled._

While I was asleep, the printer decided that its filament had jammed and stopped. The filament had not jammed. The printer
is not being silly here: stopping for a jam that isn't there costs you some time, and carrying on through a real one costs
you the print. But the penalty for a false alarm depends on somebody being awake to dismiss it, and the print sat there
until somebody was.

A 3D print is a stack of thin layers, each one melted onto the one below. My best guess is that when it finally started
again, it was laying hot plastic on a layer that had long since gone cold, and the two never properly joined. On most of
the tray you would have to go looking for this. On the back left wall, the two halves came apart.

![Close-up of the tray's back left corner, showing a horizontal split where the wall has separated between layers](/assets/img/posts/nobody-wants-to-open-autodesk/split-corner.jpg){: w="1600" h="1199" }
_The vertical gap is the cable slot, and is supposed to be there. The horizontal one is not._

I think that wall was the weakest part of the design to begin with. Everywhere else, a wall runs into a corner and the
corner holds it up. Here the corner has been removed to let the charger's cable out, so the wall just stops, thin and
unsupported at one end. That is a perfectly sensible place for a cable. It is also where I would expect a bad layer to
let go first.

I don't hold this against the model very much. The shape it gave me was printable, and it would probably have been fine if
nothing had interrupted it. But a person who has lost a few prints overnight might have moved that slot away from the
corner, or thickened the wall beside it.

## I'm keeping it

{% include gallery.html name="finished" columns=2 %}

The jar goes in its square, the bottles go in theirs, the glasses get the tall box at the back, and the pills have a trough. The split is at the back, where it
is not really visible once the tray is on the nightstand. I am going to put some glue in it. Another nine hours of printing
for that is not worth it.

I have not tried the charger yet. It is the part whose size was estimated without ever opening the product page, so if
anything in this tray doesn't fit, my money is on that.

This was one object, and an easy one: a tray, with no moving parts, where being off by a millimeter is mostly fine. I
would want a lot more measuring, and a test print, before I trusted the same process with something that has to snap
together or hold weight. (Anthropic says much the same about its stress test, which it calls an estimate.)

But most of what I would like to print is not difficult. It is a tray, sized to some things I already own, and it was
never worth learning which menu has the fillet tool in it. It was worth three photos and forty-three minutes. I expect
the printer is about to get a lot busier, and I will be checking on it before I go to bed.
