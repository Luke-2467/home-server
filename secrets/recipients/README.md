Public keys that secrets are encrypted to, besides `../../hosts/surface.pub`.

- `colmena.pub`: the hub's deploy key (`~/.ssh/colmena.pub` on CT 122), so
  `colmena apply` on the hub can decrypt secrets for `deployment.keys`.

After adding or removing a key here, re-encrypt each secret by opening it with
`../edit.sh <name>.age` and saving a change.
