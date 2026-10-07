---
description: >-
  Plugin to manage database schemas.
---

# msm

This global object is used to manage database schemas.

## Objects and Classes

| Name | Description |
| --- | --- |
| [`msm.get`](msm-get.md) | Used to get detailed information about the database schema project. |
| [`msm.set`](msm-set.md) | Used to set database schemas project values. |

## Functions

| Function | Description |
| --- | --- |
| [`cd()`](#cd) | Changes the current working directory. |
| [`create_new_project_folder()`](#create_new_project_folder) | Creates a new schema project folder. |
| [`deploy_schema()`](#deploy_schema) | Deploys the database schema |
| [`generate_deployment_script()`](#generate_deployment_script) | Generate the deployment script for a release |
| [`get_schema_diagram()`](#get_schema_diagram) | Fetches a diagram from the given source\_path |
| [`info()`](#info) | Returns basic information about this plugin. |
| [`ls()`](#ls) | Shows the content of the current working directory. |
| [`prepare_release()`](#prepare_release) | Adds a new database schema release |
| [`pwd()`](#pwd) | Returns the current working directory. |
| [`version()`](#version) | Returns the version number of the plugin |

## cd()

Changes the current working directory.

```python
msm.cd(directory)
```

| Parameter | Description |
| --- | --- |
| `directory` | String - The directory to change the current working directory to. Use .. to change to the parent directory. |

### Returns

None

## create_new_project_folder()

Creates a new schema project folder.

```python
msm.create_new_project_folder([schema_name][, target_path][, copyright_holder][, kwargs])
```

| Parameter | Description |
| --- | --- |
| `schema_name` | String - The name of the schema. |
| `target_path` | String - The path to the schema project folder. |
| `copyright_holder` | String - The name of the copyright holder. |
| `kwargs` | Dictionary - Additional options. |

### Returns

None

The kwargs parameter accepts the following options:

* overwrite\_existing: Bool - If the project folder already exists, overwrite it.
* allow\_special\_chars: Bool - If set to True, allows all characters.
* license: String - The license to use for the project.
* enforce\_target\_path: Bool - If set to true, the target\_path is created if it does not yet exist.
* copyrights: Array - The copyright notices of the project, for a project held by more than one copyright holder. When given, it takes the place of copyright\_holder.

## deploy_schema()

Deploys the database schema

```python
msm.deploy_schema([kwargs])
```

| Parameter | Description |
| --- | --- |
| `kwargs` | Dictionary - Additional options. |

Deploys the given version of the database schema. If no version is given, the latest available version will be deployed.

If an existing schema version is upgraded and backups are enabled, a dump of that schema is created first, and is loaded back should the update fail. Without backups the schema is left as the failed update leaves it, so no dump is written and nothing is restored.

A log will be written during the update.

### Returns

A string containing information about the performed operation

The kwargs parameter accepts the following options:

* schema\_project\_path: String - The path to the schema project.
* version: String - The version to deploy.
* backup\_directory: String - The directory to be used for backups.
* backup: Bool - Whether to dump an existing schema before updating it, so it can be restored if the update fails. Defaults to False.
* session: Object - The database session to use.

## generate_deployment_script()

Generate the deployment script for a release

```python
msm.generate_deployment_script([kwargs])
```

| Parameter | Description |
| --- | --- |
| `kwargs` | Dictionary - Additional options. |

### Returns

The file name of the development script

The kwargs parameter accepts the following options:

* schema\_project\_path: String - The path to the schema project.
* version: String - The new version to create the deployment script for.
* overwrite\_existing: Bool - Whether existing files should be overwritten. Defaults to False.

## get_schema_diagram()

Fetches a diagram from the given source\_path

```python
msm.get_schema_diagram([source_path][, kwargs])
```

| Parameter | Description |
| --- | --- |
| `source_path` | String - The path to the schema project folder. |
| `kwargs` | Dictionary - Additional options. |

### Returns

A dict representing the schema diagram.

The kwargs parameter accepts the following options:

* schema\_name: String - The name of the database schema when creating a new model. Defaults to mySchema.

## info()

Returns basic information about this plugin.

```python
msm.info()
```

### Returns

str

## ls()

Shows the content of the current working directory.

```python
msm.ls([path])
```

| Parameter | Description |
| --- | --- |
| `path` | String - If specified, the contents of the path relative to the current working directory will be listed. |

### Returns

A list of sub-folders of the current working directory

## prepare_release()

Adds a new database schema release

```python
msm.prepare_release([kwargs])
```

| Parameter | Description |
| --- | --- |
| `kwargs` | Dictionary - Additional options. |

### Returns

The list of generated files

The kwargs parameter accepts the following options:

* schema\_project\_path: String - The path to the schema project.
* version: String - The new version to create.
* next\_version: String - The next development version.
* allow\_to\_stay\_on\_same\_version: Bool - Whether to allow to stay on the same version for further development work. Defaults to False.
* overwrite\_existing: Bool - Whether existing files should be overwritten. Defaults to False.

## pwd()

Returns the current working directory.

```python
msm.pwd()
```

### Returns

The current working directory.

## version()

Returns the version number of the plugin

```python
msm.version()
```

### Returns

str
