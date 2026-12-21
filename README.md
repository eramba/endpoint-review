# Endpoint review

A self-check for Macs, used in eramba's internal endpoint reviews. You run one script, it reads a handful of security settings and opens a page with the results. You take a screenshot of that page and send it to the reviewer.

## Run it

1. Open Terminal (Cmd + Space, type "Terminal", press Enter).
2. Paste the line from the review announcement and press Enter. It looks like this:

   ```
   curl -fsSL https://raw.githubusercontent.com/eramba/endpoint-review/<commit>/endpoint-review.sh -o /tmp/endpoint-review.sh && bash /tmp/endpoint-review.sh
   ```

3. A page with your results opens in the browser. If a row is red, follow the "How to fix" line and run step 2 again.
4. Take a screenshot of the page and send it to the reviewer.

## What it checks

| Check | Passes when |
|---|---|
| macOS version | the latest major version is installed |
| Automatic login | it is off |
| Login password | it is not empty |
| Screen lock | the screen locks within 5 minutes, on battery and on the power adapter |
| Firewall | it is on |
| FileVault | it is on |
| Password manager | one is installed and running |
| Gatekeeper, System Integrity Protection, XProtect | all are on |
| ESET | real-time protection is active, the detection engine is recent, the license is valid |

## What it does not do

- It does not use `sudo` and does not change any setting.
- It does not connect to the network and does not send the results anywhere.
- It does not read your files, browser history or list of installed apps.
- The only thing it writes is the results page on your Desktop.

The whole script is one file, [endpoint-review.sh](endpoint-review.sh). Each check is a short numbered block, so you can read what it does before you run it.

## For the reviewer

- The settings at the top of the script hold the required macOS version, the lock time limit, the accepted password managers and the ESET switch (`CHECK_ESET=0` turns the ESET block off).
- Put a full commit ID in the line you send out, not a branch name. Everybody then runs exactly the version that was reviewed.
- The results page shows the script version. It is the first 12 characters of the file's SHA-256, so it should be the same on every screenshot:

  ```
  shasum -a 256 endpoint-review.sh | cut -c1-12
  ```

- A screenshot can be edited, like any screenshot. Check one or two devices together with their owner in each review.

## Tests

```
bash tests/run.sh
```

The tests run the script against stand-ins for the system commands, so every check can be made to fail on purpose. They read and change nothing on the Mac they run on.
