---
description: >-
  Deploys and manages MariaDB Server and MariaDB Galera Cluster deployments.
---

# dba

The dba global object deploys MariaDB on cloud vendors: managed MariaDB services where the vendor offers them, and the VMs, volumes, networks and the rest of the infrastructure to run MariaDB Server or a Galera Cluster on. Every vendor is a plugin of its own, reached as dba.vendor.&lt;name&gt;, and every function here takes the vendor's name. Objects are named with standardized object types, such as vms or managed\_mariadb\_services, whatever the vendor calls them.

## Objects and Classes

| Name | Description |
| --- | --- |
| [`dba.create`](dba-create.md) | Creates vendor objects. |
| [`dba.delete`](dba-delete.md) | Deletes vendor objects. |
| [`dba.get`](dba-get.md) | Gets information about vendor objects. |
| [`dba.list`](dba-list.md) | Lists vendors and their objects. |
| [`dba.set`](dba-set.md) | Sets the dba plugin's configuration. |
| [`dba.update`](dba-update.md) | Updates vendor objects. |
| [`dba.validate`](dba-validate.md) | Validates what vendor objects are created with. |
| [`dba.vendor`](dba-vendor.md) | The cloud vendor plugins. |

## Functions

| Function | Description |
| --- | --- |
| [`info()`](#info) | Returns basic information about this plugin. |
| [`version()`](#version) | Returns the version number of the plugin. |

## info()

Returns basic information about this plugin.

```python
dba.info()
```

### Returns

str

## version()

Returns the version number of the plugin.

```python
dba.version()
```

### Returns

str
