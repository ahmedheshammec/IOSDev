# Plan 2

## Plan Overview

This is a step by step challenge toward making actually useful IOS app

- in plan 1 we created a dummy app with just "Hello World" in it. in plan 2 we will create a useful app.

- we will use icons, make some logic and requests, get access to Gallery and save a video. 


### Implementation Plan

- i want to make an input with icon to automatically paste what's in the clipboard in that input once clicked. 

- a Download Button that will Execute the Following code (The Code is in Python so we will Refactor it to work with Swift)

  ```py
  #!/usr/bin/env python3
  """TikTok Private downloader – works on a-Shell (iPhone) and desktop."""
  
  import json
  import os
  import re
  import subprocess
  import sys
  import time
  import urllib.request
  import urllib.error
  
  RAPIDAPI_HOST = "tiktok-private1.p.rapidapi.com"
  RAPIDAPI_KEY = "6bfa3c5c78msh7dc2afca3f0b944p125a7ejsna9f62207b41b"
  
  
  def resolve_share_url(url):
      if not re.match(r"^https?:", url, re.IGNORECASE):
          return url
      try:
          req = urllib.request.Request(url, method="GET")
          with urllib.request.urlopen(req) as resp:
              return resp.url or url
      except Exception as e:
          print(f"Warning: failed to resolve share URL, continuing with input: {e}", file=sys.stderr)
          return url
  
  
  def extract_video_id(url_or_id):
      if re.fullmatch(r"\d+", url_or_id):
          return url_or_id
      m = re.search(r"/video/(\d+)", url_or_id)
      if m:
          return m.group(1)
      m = re.search(r"item_id=(\d+)", url_or_id)
      if m:
          return m.group(1)
      return None
  
  
  def fetch_aweme(video_id):
      url = f"https://{RAPIDAPI_HOST}/post/{video_id}"
      req = urllib.request.Request(url, headers={
          "x-rapidapi-host": RAPIDAPI_HOST,
          "x-rapidapi-key": RAPIDAPI_KEY,
      })
      try:
          with urllib.request.urlopen(req) as resp:
              return json.loads(resp.read())
      except urllib.error.HTTPError as e:
          raise RuntimeError(f"RapidAPI error {e.code} {e.reason}")
  
  
  def get_url_candidates(obj):
      video = (obj.get("aweme_detail") or {}).get("video") or {}
      order = ["play_addr_h264", "play_addr", "download_addr"]
      seen, out = set(), []
      for key in order:
          for u in (video.get(key) or {}).get("url_list") or []:
              if u not in seen:
                  seen.add(u)
                  out.append(u)
      return out
  
  
  def command_exists(cmd):
      try:
          subprocess.run(["command", "-v", cmd], shell=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
          return True
      except Exception:
          return False
  
  
  def try_curl(url, out_file):
      try:
          r = subprocess.run(["curl", "-L", "-o", out_file, url])
          return r.returncode == 0 and os.path.isfile(out_file) and os.path.getsize(out_file) > 0
      except FileNotFoundError:
          return False
  
  
  def download_with_urllib(url, out_file):
      try:
          req = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0"})
          with urllib.request.urlopen(req) as resp, open(out_file, "wb") as f:
              while True:
                  chunk = resp.read(1 << 16)
                  if not chunk:
                      break
                  f.write(chunk)
          return os.path.getsize(out_file) > 0
      except Exception as e:
          print(f"  urllib failed: {e}", file=sys.stderr)
          if os.path.exists(out_file):
              os.remove(out_file)
          return False
  
  
  def main():
      if len(sys.argv) < 2:
          print(f"Usage: {sys.argv[0]} <share-url|video-id>", file=sys.stderr)
          sys.exit(1)
  
      link = sys.argv[1]
      resolved = resolve_share_url(link)
      video_id = extract_video_id(resolved)
      if not video_id:
          print(f"Could not extract video ID from: {resolved}", file=sys.stderr)
          sys.exit(1)
  
      print(f"Video ID: {video_id}")
      data = fetch_aweme(video_id)
      urls = get_url_candidates(data)
      if not urls:
          print("No playable URLs found in response.", file=sys.stderr)
          sys.exit(1)
  
      print(f"Found URLs: {len(urls)}")
      epoch = int(time.time())
      out_file = os.path.join(os.getcwd(), f"video_{epoch}.mp4")
  
      # Try curl first (available in a-Shell), then fall back to pure urllib
      for u in urls:
          print(f"Trying curl: {u}")
          if try_curl(u, out_file):
              print(f"Downloaded with curl: {out_file}")
              return
  
      for u in urls:
          print(f"Trying urllib: {u}")
          if download_with_urllib(u, out_file):
              print(f"Downloaded with urllib: {out_file}")
              return
  
      print("All download attempts failed. URLs may be expired.", file=sys.stderr)
      sys.exit(1)
  
  
  if __name__ == "__main__":
      main()
  ```

  - The App Name will be TTP for TikTok Private Downloader 
  - After The link is pasted in the input and i hit the download button the script the logic will work until we get the video data and save it to the Gallery. 