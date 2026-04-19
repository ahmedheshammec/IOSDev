# Plan 4

## Plan Overview

This is a step by step challenge toward making actually useful IOS app

- in plan 2 i build an app that makes api call using http requests and download a video to the gallery and also privided another download button for public downloads. 

- in this plan we will do the same but with 1 download button and it's for Facebook. 

- we will use requests and the same following already working logic (Refactor for Swift): 

```python
#!/usr/bin/env python3
"""
Facebook Video Downloader
Simple script to download Facebook videos using FDownloader API
with dynamic token fetching
"""

import sys
import json
import re
import requests
from urllib.parse import quote
from bs4 import BeautifulSoup
from datetime import datetime

API_URL = "https://v3.fdownloader.net/api/ajaxSearch"
BASE_URL = "https://fdownloader.net"


def seed_timestamp():
    """
    Generate a unique timestamp string

    Returns:
        str: Formatted timestamp as DDMMYYYYHHMMSS with milliseconds
    """
    # Get the current date and time
    now = datetime.now()

    # Format the timestamp as DDMMYYYYHHMMSS and add milliseconds
    formatted_timestamp = now.strftime("%d%m%Y%H%M%S") + f"{now.microsecond // 1000:03}"
    return formatted_timestamp


def get_dynamic_tokens():
    """
    Fetch dynamic tokens from FDownloader website

    Returns:
        dict: Dictionary containing k_exp, k_token, and cftoken
        None: If failed to fetch tokens
    """
    print("Fetching dynamic tokens...")

    session = requests.Session()
    headers = {
        "User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.5 Safari/605.1.15",
        "Accept": "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8",
        "Accept-Language": "en-US,en;q=0.5",
        "Accept-Encoding": "gzip, deflate",
        "Connection": "keep-alive",
        "Upgrade-Insecure-Requests": "1",
    }

    try:
        # Get the main page
        response = session.get(BASE_URL, headers=headers)
        response.raise_for_status()

        html_content = response.text

        # Debug: Save HTML content to see what we're working with
        # with open('debug_page.html', 'w', encoding='utf-8') as f:
        #     f.write(html_content)

        # Method 1: Look for tokens in script tags with more flexible patterns
        k_exp_patterns = [
            r'k_exp["\']?\s*[:=]\s*["\']?(\d+)["\']?',
            r'"k_exp"\s*:\s*"?(\d+)"?',
            r'k_exp\s*=\s*["\']?(\d+)["\']?',
        ]

        k_token_patterns = [
            r'k_token["\']?\s*[:=]\s*["\']?([a-f0-9]{32,})["\']?',
            r'"k_token"\s*:\s*"([a-f0-9]{32,})"',
            r'k_token\s*=\s*["\']([a-f0-9]{32,})["\']',
        ]

        cftoken_patterns = [
            r'cftoken["\']?\s*[:=]\s*["\']?([0-9A-Za-z._-]{50,})["\']?',
            r'"cftoken"\s*:\s*"([0-9A-Za-z._-]{50,})"',
            r'cftoken\s*=\s*["\']([0-9A-Za-z._-]{50,})["\']',
            r'cf_token["\']?\s*[:=]\s*["\']?([0-9A-Za-z._-]{50,})["\']?',
            r'cloudflare["\']?\s*[:=]\s*["\']?([0-9A-Za-z._-]{50,})["\']?',
            r'token["\']?\s*[:=]\s*["\']?([0-9A-Za-z._-]{100,})["\']?',
            # Look for very long base64-like strings that could be cftoken
            r'["\']([0-9A-Za-z._-]{200,})["\']',
        ]

        # Extract tokens using patterns
        k_exp = None
        k_token = None
        cftoken = None

        # Try K_EXP patterns
        for pattern in k_exp_patterns:
            match = re.search(pattern, html_content, re.IGNORECASE)
            if match:
                k_exp = match.group(1)
                break

        # Try K_TOKEN patterns
        for pattern in k_token_patterns:
            match = re.search(pattern, html_content, re.IGNORECASE)
            if match:
                k_token = match.group(1)
                break

        # Try CFTOKEN patterns
        for pattern in cftoken_patterns:
            matches = re.findall(pattern, html_content, re.IGNORECASE)
            if matches:
                # Take the longest match as it's likely the cftoken
                cftoken = max(matches, key=len)
                # Only accept if it's long enough to be a real cftoken
                if len(cftoken) > 100:
                    break
                else:
                    cftoken = None

        # Method 2: Parse with BeautifulSoup for form inputs and data attributes
        soup = BeautifulSoup(html_content, "html.parser")

        # Look for hidden inputs or data attributes
        if not k_exp:
            k_exp_elem = (
                soup.find("input", {"name": "k_exp"})
                or soup.find("[data-k-exp]")
                or soup.find("input", {"id": "k_exp"})
            )
            if k_exp_elem:
                k_exp = k_exp_elem.get("value") or k_exp_elem.get("data-k-exp")

        if not k_token:
            k_token_elem = (
                soup.find("input", {"name": "k_token"})
                or soup.find("[data-k-token]")
                or soup.find("input", {"id": "k_token"})
            )
            if k_token_elem:
                k_token = k_token_elem.get("value") or k_token_elem.get("data-k-token")

        if not cftoken:
            cftoken_elem = (
                soup.find("input", {"name": "cftoken"})
                or soup.find("[data-cftoken]")
                or soup.find("input", {"id": "cftoken"})
            )
            if cftoken_elem:
                cftoken = cftoken_elem.get("value") or cftoken_elem.get("data-cftoken")

        # Method 3: Look in all script tags for any long tokens
        if not cftoken:
            script_tags = soup.find_all("script")
            for script in script_tags:
                if script.string:
                    # Look for very long alphanumeric strings that could be cftoken
                    long_tokens = re.findall(r"[0-9A-Za-z._-]{200,}", script.string)
                    if long_tokens:
                        cftoken = max(long_tokens, key=len)
                        break

        # Debug output
        print(f"Debug - Found tokens:")
        print(f"K_EXP: {k_exp if k_exp else 'Not found'}")
        print(f"K_TOKEN: {k_token[:16] + '...' if k_token else 'Not found'}")
        print(f"CFTOKEN length: {len(cftoken) if cftoken else 0}")

        # Validate tokens
        if k_exp and k_token:
            if cftoken and len(cftoken) > 50:
                print(f"All tokens fetched successfully!")
                return {"k_exp": k_exp, "k_token": k_token, "cftoken": cftoken}
            else:
                print("WARNING: CFTOKEN not found or too short, trying without it...")
                # Sometimes the API works without cftoken or it's optional
                return {
                    "k_exp": k_exp,
                    "k_token": k_token,
                    "cftoken": "",  # Empty string instead of None
                }
        else:
            print("ERROR: Could not extract required tokens")
            print(
                f"Found - K_EXP: {'✓' if k_exp else '✗'}, K_TOKEN: {'✓' if k_token else '✗'}, CFTOKEN: {'✓' if cftoken else '✗'}"
            )
            return None

    except requests.exceptions.RequestException as e:
        print(f"ERROR: Failed to fetch tokens - {e}")
        return None
    except Exception as e:
        print(f"ERROR: {e}")
        return None


def download_facebook_video(fb_url, output_filename=None):
    """
    Download Facebook video from URL

    Args:
        fb_url: Facebook video URL
        output_filename: Output filename (if None, generates timestamped name)

    Returns:
        True if successful, False otherwise
    """

    # Get dynamic tokens
    tokens = get_dynamic_tokens()
    if not tokens:
        print("ERROR: Failed to obtain required tokens")
        return False

    print("Fetching video info...")

    # Prepare headers
    headers = {
        "Content-Type": "application/x-www-form-urlencoded; charset=UTF-8",
        "Accept": "*/*",
        "Origin": "https://fdownloader.net",
        "User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.5 Safari/605.1.15",
        "Referer": "https://fdownloader.net/",
    }

    # Prepare data with dynamic tokens
    data = {
        "k_exp": tokens["k_exp"],
        "k_token": tokens["k_token"],
        "q": fb_url,
        "lang": "en",
        "web": "fdownloader.net",
        "v": "v2",
        "w": "",
    }

    # Add cftoken only if it exists and is not empty
    if tokens.get("cftoken"):
        data["cftoken"] = tokens["cftoken"]
        print(f"Using cftoken: {tokens['cftoken'][:32]}...")
    else:
        print("Proceeding without cftoken...")

    try:
        # Make API request
        response = requests.post(API_URL, headers=headers, data=data)
        response.raise_for_status()

        # Parse JSON response
        json_data = response.json()

        if json_data.get("status") == "ok" and "data" in json_data:
            html_content = json_data["data"]

            # Extract download links
            download_links = re.findall(
                r'href="(https://dl\.snapcdn\.app/download[^"]+)"', html_content
            )
            qualities = re.findall(
                r'<td class="video-quality">([^<]+)</td>', html_content
            )

            if download_links:
                # Use the first (best quality) link
                download_url = download_links[0]
                quality = qualities[0] if qualities else "Unknown"

                # Generate unique filename if not provided
                if not output_filename:
                    timestamp = seed_timestamp()
                    # Clean quality string for filename
                    clean_quality = re.sub(r"[^\w\-_\.]", "", quality.replace(" ", "_"))
                    output_filename = f"facebook_video_{clean_quality}_{timestamp}.mp4"

                print(f"Download URL found! Quality: {quality}")
                print(f"Saving as: {output_filename}")
                print("Downloading video...")

                # Download the video
                video_response = requests.get(download_url, stream=True)
                video_response.raise_for_status()

                # Save to file
                total_size = int(video_response.headers.get("content-length", 0))
                downloaded = 0

                with open(output_filename, "wb") as f:
                    for chunk in video_response.iter_content(chunk_size=8192):
                        if chunk:
                            f.write(chunk)
                            downloaded += len(chunk)
                            if total_size > 0:
                                progress = (downloaded / total_size) * 100
                                print(
                                    f"\rProgress: {progress:.1f}%", end="", flush=True
                                )

                print(f"\nVideo saved as: {output_filename}")
                return True
            else:
                print("ERROR: No download links found")
                return False
        else:
            error_msg = json_data.get("mess", "Unknown error")
            print(f"ERROR: {error_msg}")
            return False

    except requests.exceptions.RequestException as e:
        print(f"ERROR: Request failed - {e}")
        return False
    except json.JSONDecodeError as e:
        print(f"ERROR: Failed to parse response - {e}")
        return False
    except Exception as e:
        print(f"ERROR: {e}")
        return False


def main():
    """Main function"""
    if len(sys.argv) < 2:
        print("Usage: python3 fb_download.py <facebook_video_url> [output_filename]")
        print(
            "Example: python3 fb_download.py https://www.facebook.com/share/r/1C7MxMm7sU/?mibextid=UalRPS"
        )
        sys.exit(1)

    fb_url = sys.argv[1]
    output_filename = (
        sys.argv[2] if len(sys.argv) > 2 else None
    )  # None will trigger timestamp generation

    success = download_facebook_video(fb_url, output_filename)
    sys.exit(0 if success else 1)


if __name__ == "__main__":
    main()
```

- Let's make the ui exactly like `Challenge 2` Directory i will just change the Tiktok Icon with facebook once i confirm the logic is working as i want. 
- The App Name will be `FB Down`

