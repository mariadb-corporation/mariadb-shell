---
description: >-
  Used to set database schemas project values.
---

# msm.set

A collection of functions to set database schemas project values.

## Functions

| Function | Description |
| --- | --- |
| [`development_version()`](#development_version) | Sets the development version inside the development/schema\_next.sql file |
| [`section_sql_content()`](#section_sql_content) | Sets the SQL content of a MSM section of a file |

## development_version()

Sets the development version inside the development/schema\_next.sql file

```python
msm.set.development_version([kwargs])
```

| Parameter | Description |
| --- | --- |
| `kwargs` | Dictionary - Additional options. |

### Returns

None

The kwargs parameter accepts the following options:

* schema\_project\_path: String - The path to the schema project.
* version: String - The new version to create.

## section_sql_content()

Sets the SQL content of a MSM section of a file

```python
msm.set.section_sql_content(file_path, section_id, sql_content)
```

| Parameter | Description |
| --- | --- |
| `file_path` | String - The path of the SQL file. |
| `section_id` | String - The id of the section. |
| `sql_content` | String - The sql content to set. |

### Returns

None
