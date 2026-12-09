# Bearings Admin Control

Bearings Admin Control gives Exec and Apps leads one place to bring people into Bearings and manage users, roles, and permissions.

## Audit

Grant **View Grove audit history** (`audit.read`) to roles that should see the
Audit tab. Viewers also need the read permission for each entity type they audit.
Use **View history** on a user or role to filter directly to that record.
For the first grant, use a Honeycomb bootstrap administrator. If bootstrap was
removed after setup, see the [Honeycomb configuration](../../backend/honeycomb/README.md#configuration)
for `HONEYCOMB_BOOTSTRAP_SUBJECT`. Remove the bootstrap setting after verifying
that a durable role grants access.

The feed uses server commit time and starts with the mutation history retained
in Honeycomb. Account blocks, unblocks, password emails, system imports, and
cascading fixture deletions are recorded from the deployment of this feature.
History shows changed fields and their full before-and-after values when
Honeycomb retained both versions. Audit access should be assigned only to
administrators who may review those values.
