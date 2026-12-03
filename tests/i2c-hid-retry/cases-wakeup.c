// SPDX-License-Identifier: GPL-2.0-only
/*
 * n1x-kernel-ubuntu - harness.c's scenarios of wakeup while a probe is deferred: the device is
 * not wakeup-capable until a retry brings it up (so power/wakeup is gone and a write to it can't
 * arm a wake IRQ nothing would handle), and a retry that brings it up gives back exactly what
 * probe found. Included by harness.c, after cases-teardown.c (S_*, S[]).
 */

static const char *wake_of(void)
{
	return !client.dev.can_wakeup ? "none" : client.dev.wakeup ? "on" : "off";
}

static void wakeup_states(void)
{
	static const char *const at_probe[] = { "on", "off", "none" };
	/* what each state leaves, for a device whose wakeup was on, off or none at probe */
	static const char *const want[][3] = {
		[S_PENDING] = { "none", "none", "none" },
		[S_UP] = { "on", "off", "none" },
		[S_GAVE_UP] = { "none", "none", "none" },
	};

	for (int w = 0; w < 3; w++) {
		for (int s = S_PENDING; s <= S_GAVE_UP; s++) {
			begin("wakeup %s at probe, %s", at_probe[w], S[s]);
			client.dev.wakeup = w == 0;
			client.dev.can_wakeup = w != 2;
			SCRIPT(W.desc, -ETIMEDOUT);
			if (s == S_GAVE_UP)
				SCRIPT(W.desc, -ETIMEDOUT, -EIO);
			probe();
			if (s != S_PENDING)
				run_all();
			check("state", S[s], state_name());
			check("wakeup", want[s][w], wake_of());
			checki("capability taken and given back as needed",
			       w == 2 ? 0 : s == S_UP ? 2 : 1, client.dev.capable_changes);
			checki("a write to power/wakeup", s == S_UP && w != 2 ? 0 : -EINVAL,
			       sysfs_write_wakeup(&client.dev, true));
		}
	}
}

static void wakeup_writes(void)
{
	/* R2-01: "enabled" written while deferred can't arm it; nor through a system sleep */
	begin("power/wakeup enabled while deferred");
	SCRIPT(W.desc, -ETIMEDOUT);
	probe();
	checki("refused: there is no power/wakeup", -EINVAL, sysfs_write_wakeup(&client.dev, true));
	checki("suspend returns 0", 0, pm_suspend());
	check("asleep, it can't wake the system", "none", wake_of());
	checki("resume returns 0", 0, pm_resume());
	checki("one retry ran", 1, run_all());
	check("up, wakeup on as at probe",
	      "state=UP irq=enabled req=1 free=0 add=1 destroy=0 up=2 down=1 wake=on work=idle bufs=1/0 bad=", snap());
	checki("once up, writes work again", 0, sysfs_write_wakeup(&client.dev, false));
	check("and are kept", "off", wake_of());

	/*
	 * "disabled" written while deferred is refused too, so it can't be overridden silently
	 * later; what comes back is what probe found (a known limit: a udev rule that writes it at
	 * bind time gets an error while the device is deferred).
	 */
	begin("power/wakeup disabled while deferred");
	SCRIPT(W.desc, -ETIMEDOUT);
	probe();
	checki("refused", -EINVAL, sysfs_write_wakeup(&client.dev, false));
	run_all();
	check("up, wakeup on as at probe", "on", wake_of());

	/* Every way out of a deferred probe leaves no wakeup behind */
	begin("remove while deferred");
	SCRIPT(W.desc, -ETIMEDOUT);
	probe();
	do_remove();
	check("not wakeup-capable, as after stock's failed probe", "none", wake_of());
	checki("nothing enabled", 0, client.dev.wakeup_enables);
	begin("shutdown while deferred");
	SCRIPT(W.desc, -ETIMEDOUT);
	probe();
	do_shutdown();
	check("not wakeup-capable", "none", wake_of());
	begin("freeze and restore while deferred, then up");
	SCRIPT(W.desc, -ETIMEDOUT);
	probe();
	pm_suspend();
	check("frozen, not wakeup-capable", "none", wake_of());
	pm_restore();
	run_all();
	check("up, wakeup on", "on", wake_of());
	checki("taken once, given back once", 2, client.dev.capable_changes);
}

static void cases_wakeup(void)
{
	wakeup_states();
	wakeup_writes();
}
