# Plan 3

## Plan Overview

This is a step by step challenge toward making actually useful IOS app

- in plan 2 i build an app that makes api call using http requests and download a video to the gallery. 

- in this plan we will be making a trimming app called Concat this app asks for permission to open the gallery and view the recent album and choose a video then open that video in the app for editing. 

- once the video is opened in the app i can scroll left and right just like a do in the photos app and there's a sensitive scrubbing when i move my finger slow it will make the timeline bigger to move slower in the timeline. 

- the time line will have the current timinig in ffmpeg level precesion e.g 00:01:07.500 to milliseconds level. and on the timeline there will be two buttons to move 1 frame forward and 1 frame backward. 

- there will be a her button called "Mark" once clicked it will mark the current time as a cut target and the purpose of this is to make i can make at least one cut (two timestamps) or multiple cuts merged together in even number 2xxx. 

- after the user finishes marking all the timestamps there will be another hero button called Concat (for concatenation i used to make with ffmpeg) this botton will concat the time marks the user used and save a new video in the gallery 

- i think we will use something like avfoundation for this kind of apps. 

