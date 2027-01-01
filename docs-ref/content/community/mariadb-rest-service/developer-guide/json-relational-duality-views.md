---
description: >-
  Expose tables as flat or nested JSON documents with JSON-Relational Duality Views,
  update them with lock-free optimistic concurrency control, and design them
  visually in MariaDB Shell for VS Code.
---

# JSON-Relational Duality Views

<!--
  SYNCED: this page is maintained in mariadb-corporation/mariadb-shell, under docs-ref/content/,
  and copied one way into mariadb-docs (tools/community/mariadb-rest-service/).
  Make every change in mariadb-corporation/mariadb-shell. A change made in mariadb-docs or in the
  GitBook editor is overwritten by the next sync.
-->

## Introduction to JSON-Relational Duality Views

JSON-Relational Duality Views combine the advantages of relational schemas with the ease of use of document databases. Your data is organized both relationally and hierarchically. You can base different JSON-Relational Duality Views on the same tables, providing different JSON hierarchies over the same, shared data. Applications can access (create, query, modify) the same data as a collection of JSON documents or as a set of related tables and columns, and use both approaches at the same time.

### Use Cases

The MariaDB REST Service (MRS) supports JSON-Relational Duality Views for both the relational use case (1) and the document-centric use case (2):

1. Make a single relational table or view available through a REST endpoint.
    - Exposes the rows of a table as a set of **flat** JSON documents.
    - Lets the application take a traditional relational approach where needed.
2. Create a single REST endpoint for a set of related tables.
    - Exposes the related tables as **nested** JSON objects inside a set of JSON documents.
    - Lets the application take a document-oriented approach.

The following figure shows the two use cases:

![A flat JSON-Relational Duality View on one table next to a nested one on related tables](../../../.gitbook/assets/mariadb-rest-service/rest-view-use-cases.svg)

### JSON-Relational Duality View Workflow

You create JSON-Relational Duality Views with the [`CREATE REST VIEW`](../rest-sql-reference/rest-views.md#create-rest-view) statement or [interactively in the REST object dialog](#interactive-rest-view-design) of MariaDB Shell for VS Code.

Once a JSON-Relational Duality View exists, the following workflow applies:

- GET a document from the JSON-Relational Duality View.
- Make the changes you need to the document, including changes to the nested JSON objects.
- PUT the document back into the JSON-Relational Duality View.

The next figure shows a typical JSON document update cycle:

![A JSON document read with GET, changed by the client, and written back with PUT](../../../.gitbook/assets/mariadb-rest-service/rest-view-update-cycle.svg)

The database detects the changes in the new document and modifies the underlying rows, including all nested tables. All JSON-Relational Duality Views that share the same data reflect the change immediately. Unlike with traditional document databases, you don't have to worry about inconsistencies.

## Lock-Free Optimistic Concurrency Control

JSON-Relational Duality Views can be updated concurrently without locks. MRS computes a checksum, called ETag, for each object fetched from the database and includes it in the returned object, in the `_metadata.etag` field.

When the client submits the object back to MRS with PUT, MRS compares the ETag of the original object with the current one. If the rows of the object have changed since it was fetched, the ETags don't match, and the request fails with HTTP status code 412. The client then fetches the object again and resubmits its update based on the current version of the object.

The checksum includes all fields of the source row and of all joined rows, even filtered fields. To exclude a field from the checksum, give it the `@NOCHECK` annotation.

### Example

`GET /myService/sakila/city/1` returns the following JSON document to the client:

```json
{
    "city": "A Corua (La Corua)",
    "cityId": 1,
    "country": {
        "country": "Spain",
        "countryId": 87,
        "lastUpdate": "2006-02-15 04:44:00.000000"
    },
    "countryId": 87,
    "lastUpdate": "2006-02-15 04:45:25.000000",
    "_metadata": {
        "etag": "FFA2187AD4B98DF48EC40B3E807E0561A71D02C2F4F5A3B953AA6CB6E41CAD16"
    }
}
```

The client changes the city name to `A Coruña (La Coruña)` and submits the object with `PUT /myService/sakila/city/1`:

```json
{
    "city": "A Coruña (La Coruña)",
    "cityId": 1,
    "country": {
        "country": "Spain",
        "countryId": 87,
        "lastUpdate": "2006-02-15 04:44:00.000000"
    },
    "countryId": 87,
    "lastUpdate": "2006-02-15 04:45:25.000000",
    "_metadata": {
        "etag": "FFA2187AD4B98DF48EC40B3E807E0561A71D02C2F4F5A3B953AA6CB6E41CAD16"
    }
}
```

If the object changed between the `GET` and the `PUT` request, for example because another user updated it, the ETag check fails, and the PUT returns the error `412 Precondition Failed`.

## Updating Nested Objects

A `PUT` request takes the whole document. MRS compares it with the stored one on every level, and inserts, updates, and deletes the rows of the nested tables so that they match the document. All changes of a document are one transaction.

### What Can Be Updated

Every table in a JSON-Relational Duality View has its own `@INSERT`, `@UPDATE`, and `@DELETE` annotations. A table without annotations is read-only, regardless of the tables around it:

```sql
CREATE OR REPLACE REST VIEW /team
AS racing.team @INSERT @UPDATE @DELETE {
    id: id @KEY,
    name: name,
    drivers: racing.driver @INSERT @UPDATE @DELETE {
        id: id @KEY,
        name: name,
        awards: racing.award @DELETE {
            id: id @KEY,
            title: title
        }
    },
    sponsor: racing.sponsor @UPDATE {
        id: id @KEY,
        brand: brand
    }
};
```

With this view, a document can change a team and its drivers in every way. It can change the brand of a sponsor, or refer to another existing sponsor, but it can't create a sponsor. The awards of a driver can be removed, but not added or changed. They need `@DELETE` for a driver with awards to be removed as well: if the rows of a nested list can be neither deleted nor separated from their parent row, the parent row can't be deleted.

To change the rows of a nested table, the view must include the primary key columns of that table. Without them, MRS can't tell which row an object stands for, and accepts the nested objects only if they are unchanged. The same applies to a list that is unnested.

A request for a change that the view doesn't allow fails with HTTP status code 400 and the name of the table. Unchanged objects of a read-only table can stay in the document.

### How a Document Changes the Rows

| In the document | Nested list (1:n) | Nested object (n:1 or 1:1) |
| --- | --- | --- |
| An object with changed values | Updates the row. Needs `@UPDATE`. | Updates the row. Needs `@UPDATE`. The change is visible in all documents that refer to the row. |
| A new object without its generated key | Inserts a row. Needs `@INSERT`. Omitted fields get the default values of their columns. | Inserts a row and refers to it. Needs `@INSERT`, and `@UPDATE` on the table around it. |
| An object with the key of another existing row | Moves the row to this document. Needs `@UPDATE`. | Refers to that row instead. Needs `@UPDATE` on the table around it. |
| An object that is no longer there | Deletes the row, including its own nested lists. Needs `@DELETE`, and for the nested lists as well. With `@UPDATE` only, the row stays and its foreign key is set to `NULL`, if the column allows it. | `null` or `{}` ends the reference. The row stays. |
| The field of the list or object is omitted | The rows stay as they are. An empty list `[]` removes all rows. | The reference stays as it is. |

If the view includes the foreign key column of a nested table, its value must be that of the document the row is in. To move a row, add it to the other document instead of changing the foreign key.

An object of an existing row must be complete: if one of its fields is missing, the request fails with HTTP status code 400. Fields with the `@NOCHECK` annotation can be omitted.

Deleting a document deletes the rows of its nested lists with `@DELETE`, and sets the foreign key of those with `@UPDATE` only to `NULL`. If a nested list has neither annotation, or its foreign key can't be `NULL`, a document with rows in that list can't be deleted. Deleting a document doesn't delete the rows of nested objects, such as the sponsor, because other documents can refer to them.

### Example of Updating Nested Objects

The following request renames the first driver, adds a new one, and removes all other drivers of the team:

```text
PUT /myService/racing/team/1
```

```json
{
    "id": 1,
    "name": "Red",
    "drivers": [
        { "id": 1, "name": "Anna", "awards": [ { "id": 1, "title": "Cup" } ] },
        { "name": "Dan" }
    ],
    "sponsor": { "id": 1, "brand": "Oil" },
    "_metadata": { "etag": "AB4DD55C8D1C11398D0ED6E4509A915F0B8FE6C323235CF750EDA60DF4550E75" }
}
```

The response contains the document as it is stored now, with the generated key of the new driver and the new ETag.

The client SDKs do the same with the `update` method of a document, see [Updating Nested Objects](../client-sdk/working-with-rest-views.md#updating-nested-objects).

## Interactive REST View Design

You can write [`CREATE REST VIEW`](../rest-sql-reference/rest-views.md#create-rest-view) statements by hand, but it is often easier to design JSON-Relational Duality Views in a visual editor.

MariaDB Shell for VS Code includes the REST object dialog with a **JSON-Relational Duality** designer, in which you build even complex, nested JSON-Relational Duality Views within seconds. The **DDL Preview** button shows the REST SQL statement for the JSON-Relational Duality View as you design it.

### Building a JSON-Relational Duality View

A JSON-Relational Duality View for a single table or view is straightforward. When you [add the table in MariaDB Shell for VS Code](adding-rest-services.md#adding-a-database-object-using-mariadb-shell-for-vs-code), the JSON-Relational Duality View is created with all columns of the table in a **flat** JSON object.

![The REST object editor with the columns of a table mapped to JSON fields](../../../.gitbook/assets/mariadb-rest-service/vsc-mrs-rest-object-editor.svg)

This is equal to a [`CREATE REST VIEW`](../rest-sql-reference/rest-views.md#create-rest-view) statement without a GraphQL definition, which also adds all columns of the table as a **flat** JSON object:

```sql
CREATE OR REPLACE REST VIEW /city
AS `sakila`.`city`
AUTHENTICATION REQUIRED;

SHOW CREATE REST VIEW /city;
```

```text
+-----------------------------------------------+
| CREATE REST VIEW                              |
+-----------------------------------------------+
| CREATE OR REPLACE REST VIEW /city             |
|     ON SERVICE /myTestService SCHEMA /sakila  |
|     AS sakila.city {                          |
|         cityId: city_id,                      |
|         city: city,                           |
|         countryId: country_id,                |
|         lastUpdate: last_update               |
|     }                                         |
|     AUTHENTICATION REQUIRED                   |
|     CACHE 1;                                  |
+-----------------------------------------------+
```

`CACHE 1` is the default: the REST Daemon may answer a request from its cache for one second. See [Caching the Responses of a REST View](../rest-sql-reference/rest-views.md#caching-the-responses-of-a-rest-view).

{% hint style="info" %}
To access the REST object without authentication, clear the **Requires Auth** checkbox in the REST object dialog, or use the `AUTHENTICATION NOT REQUIRED` clause in the REST SQL statement. Do this only during development or for a REST endpoint that is meant to be public.
{% endhint %}

#### Enabling CRUD Operations

By default, only the READ operation is enabled, as the highlighted `R` next to the table shows, so the REST object accepts only read requests. In the REST object dialog, toggle each of the letters `C` (Create), `R` (Read), `U` (Update), and `D` (Delete) to enable or disable the operation.

In REST SQL, you enable the operations with annotations:

```sql
CREATE OR REPLACE REST VIEW /city
AS `sakila`.`city` @INSERT @UPDATE @DELETE
AUTHENTICATION REQUIRED;
```

The following table maps the CRUD operations to SQL operations:

| Letter | CRUD Operation | SQL Operation |
| --- | --- | --- |
| C | CREATE | INSERT |
| R | READ | SELECT |
| U | UPDATE | UPDATE |
| D | DELETE | DELETE |

### Creating a Nested JSON-Relational Duality View

When you enable a referenced table, its columns are included as a nested object in the JSON result. This works with 1:1 and 1:n relationships.

![The REST object editor with the referenced table country enabled](../../../.gitbook/assets/mariadb-rest-service/vsc-mrs-rest-object-editor-2-referenced-table.png)

The result is the following:

```text
GET /myService/sakila/city/1
```

```json
{
    "city": "A Corua (La Corua)",
    "cityId": 1,
    "country": {
        "country": "Spain",
        "countryId": 87,
        "lastUpdate": "2006-02-15 04:44:00.000000"
    },
    "countryId": 87,
    "lastUpdate": "2006-02-15 04:45:25.000000",
    "_metadata": {
        "etag": "FFA2187AD4B98DF48EC40B3E807E0561A71D02C2F4F5A3B953AA6CB6E41CAD16"
    }
}
```

### Creating a JSON-Relational Duality View with an Unnested Referenced Table

To add a column of the referenced table to the level above instead, select it in the **Unnest...** drop-down list. The referenced table is then reduced to that column.

![The REST object editor with the referenced table country unnested to one column](../../../.gitbook/assets/mariadb-rest-service/vsc-mrs-rest-object-editor-4-referenced-table-unnested.png)

The result is the following:

```text
GET /myService/sakila/city/1
```

```json
{
    "city": "A Corua (La Corua)",
    "cityId": 1,
    "country": "Spain",
    "countryId": 87,
    "lastUpdate": "2006-02-15 04:45:25.000000",
    "_metadata": {
        "etag": "48889BABCBBA1491D25DFE0D7A270FA3FDF8A16DA8E44E42C61759DE1F0D6E35"
    }
}
```

### REST View Object Identifiers

When a REST view maps to a table, the primary key of the table is the identifier of the REST documents. If the table has a composite primary key, the identifier is a comma-separated string of the values of the primary key columns.

```sql
CREATE TABLE IF NOT EXISTS sakila.my_table (id1 INT, id2 INT, name VARCHAR(3), PRIMARY KEY (id1, id2));
INSERT INTO sakila.my_table VALUES (1, 1, "foo");

CREATE OR REPLACE REST VIEW /myTable
    AS `sakila`.`my_table` @UPDATE;
```

To retrieve a specific REST document, use its identifier:

```text
GET /myService/sakila/myTable/1,1
```

```json
{
    "id1": 1,
    "id2": 1,
    "name": "foo",
    "_metadata": {
        "etag": "48819BABCBBA1491DBBDFE0D7A270FA3FDF8A16DA8E44E42C61759DE1F0D6A38"
    }
}
```

To update a specific REST document, use its identifier as well:

```text
PUT /myService/sakila/myTable/1,1
{
    "id1": 1,
    "id2": 1,
    "name": "bar"
}
```

```json
{
    "id1": 1,
    "id2": 1,
    "name": "bar",
    "_metadata": {
        "etag": "48819BABCBBA1491DBBDFE0D7A270FA3FDF8A16DA8E44E4AA62559DE1F0D6A42"
    }
}
```

A table without a primary key has no identifier, so you can't access or modify specific documents through its REST view. The same applies to a database view, which has no concept of a primary key. In both cases, the REST view needs an explicit mapping between its fields and the columns that identify a document:

- For a table, map one or more REST view fields to the identifying table columns.
- For a database view, map **all** primary key columns of every table that the view uses. The view must include these columns in its result set.

You mark the identifying fields with the `@KEY` annotation:

```sql
CREATE TABLE IF NOT EXISTS sakila.my_table (id1 INT, id2 INT, name VARCHAR(3));

CREATE OR REPLACE REST VIEW /myTable
AS `sakila`.`my_table` @UPDATE {
    id1: id1 @KEY,
    id2: id2 @KEY,
    name: name
};
```

<sub>_This page is licensed: GPLv2_</sub>
