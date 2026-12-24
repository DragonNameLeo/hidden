# Proof: rename to Watchkeeper

The memory-soak sampler now reads its heartbeat URL file under `~/.config/watchkeeper/` and calls `hb-ping` from the watchkeeper checkout.

## Sampler pings with the new path

```
Command: sample, scratch HOME, URL file under ~/.config/watchkeeper, stub hb-ping
Exit: 0
Output:
pings=1
Verdict: PASS
```

## Negative control: URL file only at the old path

```
Command: sample, scratch HOME, URL file under ~/.config/vps-mon
Exit: 0
Output:
pings=0
Verdict: RED, as expected
```

## Old-name guard

```
Command: test-no-old-product-name.sh --all (from consolelabs/watchkeeper)
Exit: 0
Output:
old-name guard: clean, 521 live files
Verdict: PASS
```

## Not proven

The LaunchAgent is not installed, so no live run. The live path exists only after the cutover root script.
