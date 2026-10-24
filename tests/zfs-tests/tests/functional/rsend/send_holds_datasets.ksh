#!/bin/ksh -p
# SPDX-License-Identifier: CDDL-1.0
#
# CDDL HEADER START
#
# This file and its contents are supplied under the terms of the
# Common Development and Distribution License ("CDDL"), version 1.0.
# You may only use this file in accordance with the terms of version
# 1.0 of the CDDL.
#
# A full copy of the text of the CDDL should have accompanied this
# source.  A copy of the CDDL is also available via the Internet at
# http://www.illumos.org/license/CDDL.
#
# CDDL HEADER END
#

#
# Copyright (c) 2026 Christos Longros
#

. $STF_SUITE/tests/functional/rsend/rsend.kshlib

#
# DESCRIPTION:
#	Verify 'zfs send -h' sends holds on filesystems and volumes and
#	'zfs receive' recreates them.
#
# STRATEGY:
#	1. Create a filesystem with a snapshot and place holds on both.
#	2. Create a replication stream with -R -h and receive it.
#	3. Verify both the dataset hold and the snapshot hold were received.
#	4. Verify 'zfs receive -h' skips the dataset hold.
#	5. Verify a stream without dataset holds does not set the
#	   DATASET_HOLDS feature flag, and a stream with them does.
#

verify_runnable "both"

function cleanup
{
	typeset ds name tag ts

	for ds in $sendfs $recvfs $recvfs2; do
		datasetexists $ds || continue
		# 'zfs holds -r' does not descend into snapshots
		zfs list -H -o name -t filesystem,snapshot -r $ds | \
		    xargs zfs holds -H | while read name tag ts; do
			zfs release $tag $name
		done
		destroy_dataset $ds "-r"
	done
}

log_assert "'zfs send -h' sends and receives dataset holds"
log_onexit cleanup

sendfs=$POOL/sendholds_ds
recvfs=$POOL2/recvholds_ds
recvfs2=$POOL2/recvholds_ds_skip

log_must zfs create $sendfs
log_must zfs snapshot $sendfs@snap
log_must zfs hold dshold $sendfs
log_must zfs hold snaphold $sendfs@snap

# Send with holds and verify both hold types are recreated on receive.
log_must eval "zfs send -R -h $sendfs@snap > $BACKDIR/stream_holds"
log_must eval "zfs recv $recvfs < $BACKDIR/stream_holds"
log_must eval "zfs holds $recvfs | grep -q dshold"
log_must eval "zfs holds $recvfs@snap | grep -q snaphold"

# Receive with -h and verify the dataset hold is skipped.
log_must eval "zfs recv -h $recvfs2 < $BACKDIR/stream_holds"
log_mustnot eval "zfs holds $recvfs2 | grep -q dshold"
log_mustnot eval "zfs holds $recvfs2@snap | grep -q snaphold"

# The DATASET_HOLDS feature flag (1 << 31) is only set when a
# filesystem or volume hold is present in the stream.
log_must zfs release dshold $sendfs
log_must eval "zfs send -R -h $sendfs@snap > $BACKDIR/stream_noholds"
typeset features
features=$(zstream dump $BACKDIR/stream_holds | \
    awk '/features =/ {print $3; exit}')
log_must test $((16#$features & (1 << 31))) -ne 0
features=$(zstream dump $BACKDIR/stream_noholds | \
    awk '/features =/ {print $3; exit}')
log_must test $((16#$features & (1 << 31))) -eq 0

log_pass "'zfs send -h' sends and receives dataset holds"
