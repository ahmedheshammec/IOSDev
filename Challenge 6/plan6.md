# Plan 6

❖ This App `GhostNode` will be a set of multiple tools and apps. 

❖ We will use cards with the `Node <Name>` of the tool (cards like we did in challenge 5) so you need to read `ByteRaptor` for reference. 

## 1- Password Genie Node

we will refactor the following logic to work with swift: 

```python

#!/bin/bash

# Set the length of the password
length=8

# Set the list of words to use
words=("Troy" "Hunt" "Alpha" "Charley" "Beta" "Cyber" "Eagle" "Black" "Cyberstorm" 
       "Byte" "Hero" "Serpent" "Ghost" "Digital" "Code" "Code" "Binary" "Binary" 
       "Ninja" "Viper" "Phoenix")

# Set the list of numbers to use
numbers=("0" "1" "2" "3" "4" "5" "6" "7" "8" "9")

# Set the list of special characters to use
characters=("@" "#" "$" "%" "&")

# Calculate the number of words in the list
num_words=${#words[@]}

# Calculate the number of numbers in the list
num_numbers=${#numbers[@]}

# Calculate the number of special characters in the list
num_characters=${#characters[@]}

# Initialize the password
password=""

# Pick a random word with a capital letter
word=""
while [[ ! "$word" =~ ^[A-Z] ]]; do
  word=$(echo ${words[$(($RANDOM % ${#words[@]}))]})
done
word=$(echo $word | tr '[:lower:]' '[:upper:]')

# Append the word to the password
password=$word

# Add one number and one special character to the password
password="$password${numbers[$(($RANDOM % $num_numbers))]}${characters[$(($RANDOM % $num_characters))]}"

# Create the rest of the password by selecting random words and numbers from the lists
for i in $(seq 1 $(($length - 3)))
do
  # Generate a random number to decide whether to use a word, a number or a special character
  use_type=$((RANDOM % 3))

  if [ $use_type -eq 0 ]
  then
    # Generate a random index between 0 and the number of words
    index=$(($RANDOM % $num_words))

    # Append the lowercase version of the word at the chosen index to the password
    password="$password${words[$index]}"
  elif [ $use_type -eq 1 ]
  then
    # Generate a random index between 0 and the number of numbers
    index=$(($RANDOM % $num_numbers))

    # Append the number at the chosen index to the password
    password="$password${numbers[$index]}"
  else
    # Generate a random index between 0 and the number of special characters
    index=$(($RANDOM % $num_characters))

    # Append the special character at the chosen index to the password
    password="$password${characters[$index]}"
  fi
done


# Copy the password to the clipboard & print it
echo "$password" | pbcopy
echo "Password: $password - has been copied to your clipboard."

```

→ With the option of course to generate a new one. 

## 2- IMG to Link Node

❖ We will refactor the following function i have in zsh: 

```zsh
imgclip () {
	local tmp="/tmp/clip.png" 
	pngpaste "$tmp" || {
		echo "❌ Clipboard does not contain an image"
		return 1
	}
	curl -s https://api.iimg.live/upload -H "Authorization: Bearer pk_public_3db6884c9c2c6f089fdfb904" -F "image=@$tmp" | jq -r '"![](" + .url + ")"' | pbcopy
	rm -f "$tmp"
	echo "✅ Image uploaded & Markdown link copied"
}

```

→ The img selection will be from gallery or files app

→ but it will copy only the link not the markdown format. 

## Quick Link Node

❖ This time we will upload files from files app e.g zip files , pdf files, ..etc. 

❖ We will refactor the following logic: 

```zsh
i= ; curl -F "file=@$i" https://store1.gofile.io/uploadFile | tee >(jq)   
```

i put the files after the `i` variable and get a response which i need to copy the link from

Example Response: 

```json
{
  "data": {
    "createTime": 1771531449,
    "downloadPage": "https://gofile.io/d/YiA4A9",
    "guestToken": "o4lqLoySBTx5nnwhjIocUW2dPjbMZGLh",
    "id": "b91c32bc-4257-45ae-a6d1-289961491fee",
    "md5": "e12942feecec9ab90c347f218d1a38b0",
    "mimetype": "text/plain; charset=utf-8",
    "modTime": 1771531449,
    "name": "pg.sh",
    "parentFolder": "fe08ee26-95bf-4437-8d0c-8efaa3019491",
    "parentFolderCode": "YiA4A9",
    "servers": [
      "store1"
    ],
    "size": 2271,
    "type": "file"
  },
  "status": "ok"
}
```

i need that downloadPage link copied to the clipboard for sharing. 

