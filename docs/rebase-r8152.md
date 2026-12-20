# Rebasing: is Canonical carrying the r8152 series (0010–0018)?

Part of step 4 of [rebase.md](rebase.md#4-see-which-patches-still-apply), for the one series
where a patch's own reverse run is not enough. `P`, `T` and `V` are as there: the patch, a fresh
tree with the patches before P applied, and Canonical's version.

0010–0018 are one series: each later patch rewrites lines of the earlier ones. If Canonical has
some of the later ones too, P can't reverse on its own: with 0010–0012 in Canonical's tree,
0010's reverse run fails 1 hunk of 10, and with 0010–0015, 3 of 10, though all of 0010 is there.
So when P is one of them, judge the series from its end, on the same tree, after the two dry
runs. This finds the last patch of the series that reverses on its own (the end of what Canonical
carries), then reverses from there down to P, for real, in bash or zsh. It changes the tree, so
unpack it afresh for any other check:

```sh
top=
for q in $(ls -r patches/ubuntu/001[0-8]-*.patch); do
	[[ $q < $P ]] && break
	if [[ -z $top ]]; then
		patch -d "$T" -p1 -R --forward --batch --dry-run --fuzz=0 --quiet < "$q" > /dev/null || continue
		top=$q
	fi
	patch -d "$T" -p1 -R --forward --batch --fuzz=0 --quiet < "$q" || { echo "stopped: $q"; break; }
	echo "carried: $q"
done
```

The loop prints nothing, too, when Canonical's last patch of the series differs from ours (a
backport that resolved a conflict, say): that patch doesn't reverse, and the ones under it can't
reverse beneath it. So when it prints no `carried:`, look for the series in Canonical's changelog,
which lists upstream subjects and wraps the long ones. This prints each subject of 0010–0018 that
it names (`tr` undoes the wrapping; the `awk` joins a folded `Subject:`):

```sh
grep -oF -f <(awk '/^Subject: /{s=$0; next} s && /^[ \t]/{s=s $0; next}
	s{gsub(/[ \t]+/, " ", s); sub(/^Subject: (\[PATCH[^]]*\] )?/, "", s); print s; s=""}' \
	patches/ubuntu/001[0-8]-*.patch) <(tr -s ' \n' '  ' < "$T/debian.nvidia-bos/changelog") |
	sort -u
```

- **`carried:` down to P and no `stopped:`: Canonical carries P up to the last
  `carried:` patch, all of them in full.** Delete each of them as rebase.md's "Reverse 0" says, then run
  `--prepare-only` again: the next patch of the series applies, or fails and gets this step again.
  No `carried:` line and no subject from the changelog means Canonical doesn't carry the series
  from P on; judge P by its own reverse run, as for any other patch. `stopped:` means Canonical's
  series differs from ours at that patch, or later commits in Canonical's tree changed its lines
  (as a 7.2+ base would, with upstream's 115553b80f77, b7ebbf9f7aea and f93836b23677 on top of
  the series). No `carried:` line but a subject from the changelog means Canonical has some of
  the series, with its own version of the last patch it has. Either way, compare ours with
  Canonical's commits by hand.

Then go on with the cases in [rebase.md](rebase.md#4-see-which-patches-still-apply).
