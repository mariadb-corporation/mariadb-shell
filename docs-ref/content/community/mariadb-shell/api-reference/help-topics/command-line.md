---
description: >-
  Command Line
---

# Command Line

The MariaDB Shell functionality is generally available as API calls, this is objects containing methods to perform specific tasks, they can be called in Python mode.

The most important functionality (available on the shell global objects) has been integrated in a way that it is possible to call it directly from the command line, by following a specific syntax.

`SYNTAX`:

mariadb-shell \[options\] -- &lt;object&gt; &lt;operation&gt; \[arguments\]

`WHERE`:

* object - a string identifying shell object to be called.
* operation - a string identifying method to be called on the object.
* arguments - arguments passed to the called method.

`DETAILS`:

The following objects can be called using this format:

* shell - shell global object.
* shell options - shell.options object.
* util - util global object.
* util debug - util.debug object.

Plugins can add objects of their own. To list the operations of an object use:

```text
-- <object> --help
```

The operation name can be given in the following naming styles:

* Camel case: (e.g. listCredentialHelpers)
* Kebab case: (e.g. list-credential-helpers)

The arguments syntax allows mixing positional and named arguments (similar to \*args and \*\*kwargs in Python):

`ARGUMENT SYNTAX`:

\[ positional\_argument \]\* \[ { named\_argument\* } \]\* \[ named\_argument \]\*

`WHERE`:

* positional\_argument - is a single string representing a value.
* named\_argument - a string in the form of --argument-name\[=value\]

A positional\_argument is defined by the following rules:

* positional\_argument ::= value
* value   ::= string \| integer \| float \| boolean \| null \| list \| dictionary
* string  ::= plain string, quoted if contains whitespace characters
* integer ::= plain integer
* float   ::= plain float
* boolean ::= 1 \| 0 \| true \| false
* null    ::= null
* list    ::= JSON array, e.g. \[1,"a"\]
* dictionary ::= JSON object, e.g. {"key":1}

Positional arguments are passed to the function call in the order they are defined.

Named arguments represent a dictionary option that the method is expecting. It is created by prepending the option name with double dash and can also be specified either using camelCaseNaming or kebab-case-naming, examples:

```text
--anOptionName[=value]
--an-option-name[=value]
```

If the value is not provided the option name will be handled as a boolean option with a default value of TRUE.

A value that is valid JSON takes its JSON type, anything else is a string. To give the type explicitly, write it after the option name:

```text
--argument-name:type=value
```

Where type is one of str, int, uint, float, bool, null, list, dict or json, e.g. `--port:str=3306` passes the string "3306".

Following are some examples of command line calls as well as how they are mapped to the API method call.

**Example:**

```python
$ mariadb-shell -- shell options set-persist history.autoSave true
```

MariaDB Py&gt; shell.options.set\_persist("history.autoSave", True)
