---
description: >-
  Used to get detailed information about the database schema project.
---

# msm.get

A collection of functions to get information about the database schema project.

## Functions

| Function | Description |
| --- | --- |
| [`available_licenses()`](#available_licenses) | Returns the list of available licenses |
| [`deployment_script_versions()`](#deployment_script_versions) | Adds a new database schema release |
| [`last_deployment_version()`](#last_deployment_version) | Returns the last deployment version of the database schema |
| [`last_released_version()`](#last_released_version) | Returns the last released version of the database schema |
| [`project_information()`](#project_information) | Returns information about the schema project |
| [`project_settings()`](#project_settings) | Returns information about the schema project |
| [`released_versions()`](#released_versions) | Returns the all released version of the database schema |
| [`schema_exists()`](#schema_exists) | Checks whether the given schema exists |
| [`schema_is_managed()`](#schema_is_managed) | Checks whether the given schema is managed by MSM |
| [`schema_version()`](#schema_version) | Returns the current version of the database schema |
| [`sql_content_from_section()`](#sql_content_from_section) | Returns the SQL content of a MSM section |

## available_licenses()

Returns the list of available licenses

```python
msm.get.available_licenses()
```

### Returns

The available licenses as a list of strings

## deployment_script_versions()

Adds a new database schema release

```python
msm.get.deployment_script_versions([kwargs])
```

| Parameter | Description |
| --- | --- |
| `kwargs` | Dictionary - Additional options. |

### Returns

The list of deployed versions or None

The kwargs parameter accepts the following options:

* schema\_project\_path: String - The path to the schema project.

## last_deployment_version()

Returns the last deployment version of the database schema

```python
msm.get.last_deployment_version([kwargs])
```

| Parameter | Description |
| --- | --- |
| `kwargs` | Dictionary - Additional options. |

### Returns

The last deployment version

The kwargs parameter accepts the following options:

* schema\_project\_path: String - The path to the schema project.

## last_released_version()

Returns the last released version of the database schema

```python
msm.get.last_released_version([kwargs])
```

| Parameter | Description |
| --- | --- |
| `kwargs` | Dictionary - Additional options. |

### Returns

The last released version

The kwargs parameter accepts the following options:

* schema\_project\_path: String - The path to the schema project.

## project_information()

Returns information about the schema project

```python
msm.get.project_information([kwargs])
```

| Parameter | Description |
| --- | --- |
| `kwargs` | Dictionary - Additional options. |

### Returns

A dict with information about the schema project.

The kwargs parameter accepts the following options:

* schema\_project\_path: String - The path to the schema project.

## project_settings()

Returns information about the schema project

```python
msm.get.project_settings([kwargs])
```

| Parameter | Description |
| --- | --- |
| `kwargs` | Dictionary - Additional options. |

### Returns

A dict with information about the schema project.

The kwargs parameter accepts the following options:

* schema\_project\_path: String - The path to the schema project.

## released_versions()

Returns the all released version of the database schema

```python
msm.get.released_versions([kwargs])
```

| Parameter | Description |
| --- | --- |
| `kwargs` | Dictionary - Additional options. |

### Returns

The list of released versions or None

The kwargs parameter accepts the following options:

* schema\_project\_path: String - The path to the schema project.

## schema_exists()

Checks whether the given schema exists

```python
msm.get.schema_exists([kwargs])
```

| Parameter | Description |
| --- | --- |
| `kwargs` | Dictionary - Additional options. |

### Returns

True if the schema exists

The kwargs parameter accepts the following options:

* schema\_project\_path: String - The path to the schema project.
* session: Object - The database session to use.

## schema_is_managed()

Checks whether the given schema is managed by MSM

```python
msm.get.schema_is_managed([kwargs])
```

| Parameter | Description |
| --- | --- |
| `kwargs` | Dictionary - Additional options. |

### Returns

True if the schema is managed by MSM

The kwargs parameter accepts the following options:

* schema\_project\_path: String - The path to the schema project.
* session: Object - The database session to use.

## schema_version()

Returns the current version of the database schema

```python
msm.get.schema_version([kwargs])
```

| Parameter | Description |
| --- | --- |
| `kwargs` | Dictionary - Additional options. |

### Returns

The current version as string or None if not managed by MSM

The kwargs parameter accepts the following options:

* schema\_project\_path: String - The path to the schema project.
* session: Object - The database session to use.

## sql_content_from_section()

Returns the SQL content of a MSM section

```python
msm.get.sql_content_from_section(file_path, section_id)
```

| Parameter | Description |
| --- | --- |
| `file_path` | String - The path of the SQL file. |
| `section_id` | String - The id of the section. |

### Returns

The SQL content as string
