#@<OUT> shell
NAME
      shell - Gives access to general purpose functions and properties.

DESCRIPTION
      Gives access to general purpose functions and properties.

PROPERTIES
      options
            Gives access to options impacting shell behavior.

      reports
            Gives access to built-in and user-defined reports.

FUNCTIONS
      add_extension_object_member(object, name, member[, definition])
            Adds a member to an extension object.

      auto_complete_sql(statement, options)
            Auto-completes the given SQL statement.

      connect(connectionData[, password])
            Establishes the shell global session.

?{__have_admin_api}
      connect_to_primary([connectionData][, password])
            Establishes the shell global session, connecting to a primary of an
            InnoDB cluster or ReplicaSet.

?{}
      create_context(options)
            Create a shell context wrapper used in multiuser environments. The
            returned object should be explicitly deleted when no longer needed.

      create_extension_object()
            Creates an extension object, it can be used to extend shell
            functionality.

      create_result([data])
            Creates a ShellResult object from the given data.

      delete_all_credentials()
            Deletes all credentials managed by the configured helper.

      delete_all_secrets([options])
            Deletes all secrets of a group managed by the configured helper.

      delete_credential(url)
            Deletes credential for the given URL using the configured helper.

      delete_secret(key[, options])
            Deletes secret for the given key using the configured helper.

      disable_pager()
            Disables pager for the current scripting mode.

      disconnect()
            Disconnects the global session.

      dump_rows(result, format)
            Formats and dumps the given resultset object to the console.

      enable_pager()
            Enables pager specified in shell.options.pager for the current
            scripting mode.

      get_session()
            Returns the global session.

      help([member])
            Provides help about this object and its members

      list_credential_helpers()
            Returns a list of strings, where each string is a name of a helper
            available on the current platform.

      list_credentials()
            Retrieves a list of all URLs stored by the configured helper.

      list_secrets([options])
            Retrieves a list of the keys of a group's secrets stored by the
            configured helper.

      list_sql_handlers()
            Lists the name and description of any registered SQL handlers.

      list_ssh_connections()
            Retrieves a list of all active SSH tunnels.

      log(level, message)
            Logs an entry to the shell's log file.

      open_session([connectionData][, password])
            Establishes and returns session.

      parse_uri(uri)
            Utility function to parse a URI string.

      print(text[, type])
            Prints text with a specific formatting.

      prompt(message[, options])
            Utility function to prompt data from the user.

      read_secret(key[, options])
            Reads secret for the given key using the configured helper.

      reconnect()
            Reconnect the global session.

      register_global(name, object[, definition])
            Registers an extension object as a shell global object.

      register_report(name, type, report[, description])
            Registers a new user-defined report.

      register_sql_handler(name, description, prefixes, callback)
            Registers a custom SQL Handler to intercept and handle matching SQL
            statements.

      set_current_schema(name)
            Sets the active schema on the global session.

      set_session(session)
            Sets the global session.

      status()
            Shows connection status info for the shell.

      store_credential(url[, password])
            Stores given credential using the configured helper.

      store_secret(key[, value][, options])
            Stores given secret using the configured helper.

      unparse_uri(options)
            Formats the given connection options to a URI string suitable for
            MariaDB Shell.

CLASSES
 - ShellContextWrapper Holds shell context which is used by a thread, gives
                       access to the shell context object through get_shell().

#@<OUT> shell.add_extension_object_member
NAME
      add_extension_object_member - Adds a member to an extension object.

SYNTAX
      shell.add_extension_object_member(object, name, member[, definition])

WHERE
      object: The object to which the member will be added.
      name: The name of the member being added.
      member: The member being added.
      definition: Dictionary with help information about the member.

DESCRIPTION
      The name parameter must be a valid identifier, this is, it should follow
      the pattern [_|a..z|A..Z]([_|a..z|A..Z|0..9])*

      The member parameter can be any of:

      - An extension object
      - A function
      - Scalar values: boolean, integer, float, string
      - Array
      - Dictionary
      - None/Null

      When an extension object is added as a member, a read only property will
      be added into the target extension object.

      When a function is added as member, it will be callable on the extension
      object but it will not be possible to overwrite it with a new value or
      function.

      When any of the other types are added as a member, a read/write property
      will be added into the target extension object, it will be possible to
      update the value without any restriction.

      IMPORTANT: every member added into an extensible object will be available
      only when the object is registered, this is, registered as a global shell
      object, or added as a member of another object that is already
      registered.

      The definition parameter is an optional and can be used to define
      additional information for the member.

      The member definition accepts the following attributes:

      - brief: optional string containing a brief description of the member
        being added.
      - details: optional array of strings containing detailed information
        about the member being added.

      This information will be integrated into the shell help to be available
      through the built in help system (\?).

      When adding a function, the following attributes are also allowed on the
      member definition:

      - parameters: a list of parameter definitions for each parameter that the
        function accepts.
      - cli: a boolean value, false by default, indicating whether the function
        can also be called from the command line, as in mariadb-shell -- object
        function.

      A parameter definition is a dictionary with the following attributes:

      - name: required, the name of the parameter, must be a valid identifier.
      - type: the data type of the parameter, allowed values include: string,
        integer, bool, float, array, dictionary, object. If not given, the
        parameter accepts a value of any type.
      - required: a boolean value indicating whether the parameter is mandatory
        or optional.
      - default: the value the parameter takes when it is not given.
      - brief: a string with a short description of the parameter.
      - details: a string array with additional details about the parameter.

      The information defined on the brief and details attributes will also be
      added to the function help on the built in help system (\?).

      If a parameter's type is 'string' the following attribute is also allowed
      on the parameter definition dictionary:

      - values: string array with the only values that are allowed for the
        parameter.

      If a parameter's type is 'object' the following attributes are also
      allowed on the parameter definition dictionary:

      - class: string defining the class of object allowed as parameter values.
      - classes: string array defining multiple classes of objects allowed as
        parameter values.

      The values for the class(es) properties must be a valid class exposed
      through the different APIs. For details use:

      - \? mysql
?{__have_x_protocol}
      - \? mysqlx
?{}
?{__have_admin_api}
      - \? adminapi
?{}
      - \? shellapi

      To get the class name for a global object or a registered extension call
      the print function passing as parameter the object, i.e. "Shell" is the
      class name for the built in shell global object:

      mysql-js> print(shell)
      <Shell>
      mysql-js>

      If a parameter's type is 'dictionary' the following attribute is also
      allowed on the parameter definition dictionary:

      - options: list of option definition dictionaries defining the allowed
        options that can be passed on the dictionary parameter.

      An option definition dictionary follows exactly the same rules as the
      parameter definition dictionary except for one: on a parameter definition
      dictionary, required parameters must be defined first, option definition
      dictionaries do not have this restriction.

#@<OUT> shell.auto_complete_sql
NAME
      auto_complete_sql - Auto-completes the given SQL statement.

SYNTAX
      shell.auto_complete_sql(statement, options)

WHERE
      statement: A SQL statement to be auto-completed.
      options: A dictionary with the auto-completion options.

RETURNS
      A dictionary describing the auto-completion candidates.

DESCRIPTION
      The following options are supported:

      - serverVersion: string (required) - Version of the server grammar,
        format "major.minor.patch".
      - sqlMode: string (required) - SQL_MODE to use.
      - statementOffset: unsigned int (default: the last offset) - zero-based
        offset position of the caret in statement.
      - uppercaseKeywords: bool (default: true) - Whether keywords returned in
        the result should be upper case.
      - filtered: bool (default: true) - Whether explicit candidate names
        returned in the result should be filtered using the prefix which is
        being auto-completed.

      Return value

      This function returns a dictionary describing candidates which can be
      used to auto-complete the given statement at the given caret position:
      {
        "context": {
          "prefix": string,
          "qualifier": list of strings,
          "references": list of dictionaries,
          "labels": list of strings,
        },
        "keywords": list of strings,
        "functions": list of strings,
        "candidates": list of strings,
      }

      where:

      - context - context of the auto-completion operation
      - prefix - prefix (possibly empty) that is being auto-completed
      - qualifier - optional, one or two unquoted identifiers which were typed
        so far
      - references - optional, references detected in the statement
      - labels - optional, labels in labelled blocks
      - keywords - optional, candidate keywords
      - functions - optional, candidate MySQL library (runtime) functions whose
        names are also keywords
      - candidates - optional, candidate DB object types

      The references list contains dictionaries with the following keys:

      - schema - optional, name of the schema
      - table - name of the table referenced in the statement
      - alias - optional, alias of the table

      The candidates list contains one or more of the following values:

      - "schemas" - schemas
      - "tables" - tables
      - "views" - views
      - "columns" - columns
      - "internalColumns" - columns which refer to just the given table
      - "procedures" - stored procedures
      - "functions" - stored functions
      - "triggers" - triggers
      - "events" - events
      - "engines" - MySQL storage engines
      - "udfs" - user defined functions
      - "runtimeFunctions" - MySQL library (runtime) functions
      - "logfileGroups" - logfile groups
      - "userVars" - user variables
      - "systemVars" - system variables
      - "tablespaces" - tablespaces
      - "users" - user accounts
      - "charsets" - character sets
      - "collations" - collations
      - "plugins" - plugins
      - "labels" - labels in labelled blocks

#@<OUT> shell.connect
NAME
      connect - Establishes the shell global session.

SYNTAX
      shell.connect(connectionData[, password])

WHERE
      connectionData: the connection data to be used to establish the session.
      password: The password to be used when establishing the session.

DESCRIPTION
      This function will establish the global session with the received
      connection data.

      The password may be included on the connectionData, the optional
      parameter should be used only if the connectionData does not contain it
      already. If both are specified, the password parameter will override the
      password defined on the connectionData.

      Connection Data

      The connection data may be specified in the following formats:

      - A URI string
      - A dictionary with the connection options

      A basic URI string has the following format:

      [scheme://][user[:password]@]<host[:port]|socket>[/schema][?option=value&option=value...]

      For additional information on connection data use \? connection.

#@<OUT> Help on connect_to_primary
NAME
      connect_to_primary - Establishes the shell global session, connecting to
                           a primary of an InnoDB cluster or ReplicaSet.

SYNTAX
      shell.connect_to_primary([connectionData][, password])

WHERE
      connectionData: The connection data to be used to establish the session.
      password: The password to be used when establishing the session.

RETURNS
      The established session.

DESCRIPTION
      Ensures that the target server is a member of an InnoDB cluster or
      ReplicaSet and if it is not a PRIMARY, finds the PRIMARY and connects to
      it. Sets the global session object to the established session and returns
      that object.

      If connectionData is not given, this function uses the global shell
      session, if there is none, an exception is raised.

      The password may be included on the connectionData, the optional
      parameter should be used only if the connectionData does not contain it
      already. If both are specified, the password parameter will override the
      password defined on the connectionData.

      Connection Data

      The connection data may be specified in the following formats:

      - A URI string
      - A dictionary with the connection options

      A basic URI string has the following format:

      [scheme://][user[:password]@]<host[:port]|socket>[/schema][?option=value&option=value...]

      For additional information on connection data use \? connection.

EXCEPTIONS
      RuntimeError in the following scenarios:

      - If connectionData was not given and there is no global shell session.
      - If there is no primary member of an InnoDB cluster or ReplicaSet.
      - If the target server is not a member of an InnoDB cluster or
        ReplicaSet.

#@<OUT> shell.create_extension_object
NAME
      create_extension_object - Creates an extension object, it can be used to
                                extend shell functionality.

SYNTAX
      shell.create_extension_object()

DESCRIPTION
      An extension object is defined by adding members in it (properties and
      functions).

      An extension object can be either added as a property of another
      extension object or registered as a shell global object.

      An extension object is usable only when it has been registered as a
      global object or when it has been added into another extension object
      that is member in an other registered object.

#@<OUT> shell.create_result
NAME
      create_result - Creates a ShellResult object from the given data.

SYNTAX
      shell.create_result([data])

WHERE
      data: Either a dictionary or a list of dictionaries with the data to be
            used in the result.

RETURNS
      ShellResult object representing the given data.

DESCRIPTION
      A result can be created using a dictionary with the following elements
      (all of them optional):

      - "affectedItemsCount" - The number of record affected by the SQL
        statement that produced the result.
      - "info" - Additional information about the result.
      - "executionTime" - The execution time of the SQL statement that produced
        this result.
      - "autoIncrementValue" - the last integer auto generated id (for insert
        operations).
      - "warnings" - a list of warnings associated to the Result.
      - "columns" - a list with the columns of the Result, in order.
      - "data" - a list of records in the Result. A record is either a
        dictionary, mapping column names to values, or, when "columns" is
        given, a list of values in the order of the columns. All the records
        must use the same form.

      Creating a Result using an empty Dictionary is the same as creating an OK
      result with no data.

      A column is defined either as a string with its name, or as a dictionary
      with the following elements:

      - "name" - the name of the column, mandatory.
      - "type" - one of: string, integer, float, double, decimal, json, date,
        time, datetime, bytes. A decimal value is a number, or a string with
        its exact digits, such as "1234.50".
      - "flags" - a string with a list of flags, separated by commas or spaces:
        blob, timestamp, unsigned, zerofill, binary, enum, set.
      - "length" - the length of the column.

      The type, flags and length that are not given are deduced from the values
      of the first record.

      A warning is defined as a dictionary with the following elements:

      - "level" - holds the warning type: warning or note.
      - "code" - integer number identifying the warning code, 0 if not given.
      - "message" - describes the actual warning.

      When defining warnings, both level and message are mandatory.

      It is possible to create a multi-result Result object, to do so, instead
      of using a single data dictionary, provide a list of data dictionaries
      following the specification mentioned above.

      An item of that list can also define an error instead of a result, using
      the following elements:

      - "error" - the error message, mandatory.
      - "code" - integer number identifying the error code.
      - "sqlstate" - the SQL state of the error.

      The error is raised when the multi-result Result reaches that item.

#@<OUT> shell.delete_all_credentials
NAME
      delete_all_credentials - Deletes all credentials managed by the
                               configured helper.

SYNTAX
      shell.delete_all_credentials()

EXCEPTIONS
      Throws RuntimeError in the following scenarios:

      - if configured credential helper is invalid.
      - if deleting the credentials fails.

#@<OUT> shell.delete_all_secrets
NAME
      delete_all_secrets - Deletes all secrets of a group managed by the
                           configured helper.

SYNTAX
      shell.delete_all_secrets([options])

WHERE
      options: Dictionary with options for the operation.

DESCRIPTION
      The following options are supported:

      - group: string (default: "generic") - The group whose secrets are
        deleted. Secrets of other groups are not affected.

      Secret groups

      Every secret belongs to a group, and a key is unique only within its
      group. The group is selected with the group option: either a UUID, or
      "generic", the default group used when no group is given. A function only
      sees the secrets of the group it is given.

      Groups keep the secrets of different applications or users apart, they do
      not protect them from each other: the group of a secret is not secret,
      and anyone who can read the secrets of one group can read the secrets of
      every group.

#@<OUT> shell.delete_credential
NAME
      delete_credential - Deletes credential for the given URL using the
                          configured helper.

SYNTAX
      shell.delete_credential(url)

WHERE
      url: URL of the server to delete.

DESCRIPTION
      URL needs to be in the following form: user@(host[:port]|socket).

EXCEPTIONS
      Throws ValueError if URL has invalid form.

      Throws RuntimeError in the following scenarios:

      - if configured credential helper is invalid.
      - if deleting the credential fails.

#@<OUT> shell.delete_secret
NAME
      delete_secret - Deletes secret for the given key using the configured
                      helper.

SYNTAX
      shell.delete_secret(key[, options])

WHERE
      key: A key of the secret to delete.
      options: Dictionary with options for the operation.

DESCRIPTION
      The following options are supported:

      - group: string (default: "generic") - The group of the secret.

      Secret groups

      Every secret belongs to a group, and a key is unique only within its
      group. The group is selected with the group option: either a UUID, or
      "generic", the default group used when no group is given. A function only
      sees the secrets of the group it is given.

      Groups keep the secrets of different applications or users apart, they do
      not protect them from each other: the group of a secret is not secret,
      and anyone who can read the secrets of one group can read the secrets of
      every group.

#@<OUT> shell.disable_pager
NAME
      disable_pager - Disables pager for the current scripting mode.

SYNTAX
      shell.disable_pager()

DESCRIPTION
      The current value of shell.options.pager option is not changed by calling
      this method.

      This method has no effect in non-interactive mode.

#@<OUT> shell.enable_pager
NAME
      enable_pager - Enables pager specified in shell.options.pager for the
                     current scripting mode.

SYNTAX
      shell.enable_pager()

DESCRIPTION
      All subsequent text output (except for prompts and user interaction) is
      going to be forwarded to the pager.

      This behavior is in effect until disable_pager() is called or current
      scripting mode is changed.

      Changing the scripting mode has the same effect as calling
      disable_pager().

      If the value of shell.options.pager option is changed after this method
      has been called, the new pager will be automatically used.

      If shell.options.pager option is set to an empty string when this method
      is called, pager will not be active until shell.options.pager is set to a
      non-empty string.

      This method has no effect in non-interactive mode.

#@<OUT> shell.get_session
NAME
      get_session - Returns the global session.

SYNTAX
      shell.get_session()

DESCRIPTION
      The returned object will be either a ClassicSession or a Session object,
      depending on how the global session was created.

#@<OUT> shell.help
NAME
      help - Provides help about this object and its members

SYNTAX
      shell.help([member])

WHERE
      member: If specified, provides detailed information on the given member.

#@<OUT> shell.list_credential_helpers
NAME
      list_credential_helpers - Returns a list of strings, where each string is
                                a name of a helper available on the current
                                platform.

SYNTAX
      shell.list_credential_helpers()

RETURNS
      A list of string with names of available credential helpers.

DESCRIPTION
      The special values "default" and "<disabled>" are not on the list.

      Only values on this list (plus "default" and "<disabled>") can be used to
      set the "credentialStore.helper" Shell option.

      Limitations:

?{not __mariadb_build}
      - The login-path helper cannot store secrets longer than 78 characters.
?{}
      - The login-path helper cannot store the following characters: '\0',
        '0x03', '0x04', '\n', '\r', '0x0F', '0x11', '0x12', '0x13', '0x15',
        '0x16', '0x17', '0x19', '0x1A', '0x1C', '0x7F'.
      - The keychain helper cannot store the following characters: '\0',
        '\n'.
      - The secret-service helper can only store UTF-8 encoded strings.

#@<OUT> shell.list_credentials
NAME
      list_credentials - Retrieves a list of all URLs stored by the configured
                         helper.

SYNTAX
      shell.list_credentials()

RETURNS
      A list of URLs stored by the configured credential helper.

EXCEPTIONS
      Throws RuntimeError in the following scenarios:

      - if configured credential helper is invalid.
      - if listing the URLs fails.

#@<OUT> shell.list_secrets
NAME
      list_secrets - Retrieves a list of the keys of a group's secrets stored
                     by the configured helper.

SYNTAX
      shell.list_secrets([options])

WHERE
      options: Dictionary with options for the operation.

RETURNS
      A list of keys, or a list of dictionaries if allGroups is set.

DESCRIPTION
      The following options are supported:

      - group: string (default: "generic") - The group whose keys are listed.
      - allGroups: bool (default: false) - List the secrets of every group.
        Each secret is then returned as a dictionary with the key and the group
        of the secret. Cannot be used together with group.

      Secret groups

      Every secret belongs to a group, and a key is unique only within its
      group. The group is selected with the group option: either a UUID, or
      "generic", the default group used when no group is given. A function only
      sees the secrets of the group it is given.

      Groups keep the secrets of different applications or users apart, they do
      not protect them from each other: the group of a secret is not secret,
      and anyone who can read the secrets of one group can read the secrets of
      every group.

#@<OUT> shell.list_ssh_connections
NAME
      list_ssh_connections - Retrieves a list of all active SSH tunnels.

SYNTAX
      shell.list_ssh_connections()

RETURNS
      A list of active SSH tunnel connections.

#@<OUT> shell.log
NAME
      log - Logs an entry to the shell's log file.

SYNTAX
      shell.log(level, message)

WHERE
      level: one of ERROR, WARNING, INFO, DEBUG, DEBUG2, DEBUG3 as a string
      message: the text to be logged

DESCRIPTION
      Only messages that have a level value equal to or lower than the active
      one (set via --log-level) are logged.

#@<OUT> shell.options
NAME
      options - Gives access to options impacting shell behavior.

SYNTAX
      shell.options

DESCRIPTION
      The options object acts as a dictionary, it may contain the following
      attributes:

      - autocomplete.nameCache: true if auto-refresh of DB object name cache is
        enabled. The \rehash command can be used for manual refresh.
      - batchContinueOnError: read-only, boolean value to indicate if the
        execution of an SQL script in batch mode shall continue if errors occur
      - connectTimeout: float, default connection timeout used by Shell
        sessions, in seconds
      - credentialStore.excludeFilters: array of URLs for which automatic
        password storage is disabled, supports glob characters '*' and '?'
      - credentialStore.helper: name of the credential helper to use to
        fetch/store passwords; a special value "default" is supported to use
        platform default helper; a special value "<disabled>" is supported to
        disable the credential store
      - credentialStore.savePasswords: controls automatic password storage,
        allowed values: "always", "prompt" or "never"
?{__have_admin_api}
      - dba.connectTimeout: float, default connection timeout used for sessions
        created in AdminAPI operations, in seconds
      - dba.connectivityChecks: bool, checks SSL settings and network
        connectivity between instances when creating a cluster, replicaset or
        clusterset, or adding an instance to one
      - dba.gtidWaitTimeout: timeout value in seconds to wait for GTIDs to be
        synchronized
      - dba.restartWaitTimeout: timeout in seconds to wait for MySQL server to
        come back after a restart during clone recovery
      - dba.versionCompatibilityChecks: bool, checks version compatibility for
        asynchronous replication when managing a ReplicaSet, ClusterSet, or a
        Cluster with Read-Replicas.
?{}
      - defaultCompress: Enable compression in client/server protocol by
        default in global shell sessions.
      - defaultMode: shell mode to use when shell is started, allowed values:
        "py" or "sql"; without a value, the shell starts in SQL mode
?{__have_x_protocol}
      - devapi.dbObjectHandles: true to enable schema collection and table name
        aliases in the db object, for DevAPI operations
?{}
      - history.autoSave: true to save command history when exiting the shell
      - history.maxSize: number of entries to keep in command history
      - history.sql.ignorePattern: colon separated list of glob patterns to
        filter out of the command history in SQL mode
      - history.sql.syslog: true to log filtered interactive commands to the
        system log, filtering of commands depends on the value of
        history.sql.ignorePattern
      - interactive: read-only, boolean value that indicates if the shell is
        running in interactive mode
      - logFile: read-only, path to the log file. Use --log-file to change the
        location.
      - logLevel: current log level, allowed values are integers between 1 and
        8, or one of: "none", "internal", "error", "warning", "info", "debug",
        "debug2", "debug3". If value is prefixed with '@', log messages are
        also written to the stderr.
      - logSql: Log SQL statements: off - none of SQL statements will be
        logged; error (default) - SQL statement with error message will be
        logged only when error occurs; on - all SQL statements will be logged
        except these which match any of logSql.ignorePattern and
        logSql.ignorePatternUnsafe glob pattern; all - all SQL statements will
        be logged except these which match any of logSql.ignorePatternUnsafe
        glob pattern; unfiltered - all SQL statements will be logged
      - logSql.ignorePattern: Colon separated list of glob patterns to filter
        out SQL queries to be logged when logSql is set to "on". Default:
        *SELECT*:*SHOW*
      - logSql.ignorePatternUnsafe: Colon separated list of glob patterns to
        filter out SQL queries to be logged when logSql is set to "all".
        Default: *IDENTIFIED*:*PASSWORD*:*SECRET*
      - mysqlPluginDir: Directory for client-side authentication plugins
      - oci.configFile: Path to OCI (Oracle Cloud Infrastructure) configuration
        file
      - oci.profile: Specify which section in oci.configFile will be used as
        profile settings
      - pager: string which specifies the external command which is going to be
        used to display the paged output
      - passwordsFromStdin: boolean value that indicates if the shell should
        read passwords from stdin instead of the tty
      - resultFormat: controls the type of output produced for SQL results
      - sandboxDir: default path where the sandbox plugin deploys new sandbox
        instances
?{__have_x_protocol}
      - showColumnTypeInfo: display column type information in SQL mode. Please
        be aware that output may depend on the protocol you are using to
        connect to the server, e.g. DbType field is approximated when using X
        protocol.
?{}
?{not __have_x_protocol}
      - showColumnTypeInfo: display column type information in SQL mode.
?{}
      - showWarnings: boolean value to indicate whether warnings shall be
        included when printing a SQL result
      - slashCommands: boolean value, default true, to indicate whether shell
        commands are also accepted with a / prefix, e.g. /quit or /status, as
        well as with the \ prefix
      - ssh.bufferSize integer, default 10240 bytes, used for tunnel data
        transfer
      - ssh.configFile string, default empty, custom path for SSH
        configuration. If not defined, the standard SSH paths will be used
        (~/.ssh/config).
?{__have_admin_api}
      - useWizards: read-only, boolean value to indicate if interactive
        prompting and wizards are enabled by default in AdminAPI and others.
        Use --no-wizard to disable.
?{}
?{not __have_admin_api}
      - useWizards: read-only, boolean value to indicate if interactive
        prompting and wizards are enabled by default. Use --no-wizard to
        disable.
?{}
      - verbose: 0..4, verbose output level. If >0, additional output that may
        help diagnose issues is printed to the screen. Larger values mean more
        verbose. Default is 0.

      The resultFormat option supports the following values to modify the
      format of printed query results:

      - table: tabular format with a ascii character frame (default)
      - tabbed: tabular format with no frame, columns separated by tabs
      - vertical: displays the outputs vertically, one line per column value
      - json: same as json/pretty
      - ndjson: newline delimited JSON, same as json/raw
      - json/array: one JSON document per line, inside an array
      - json/pretty: pretty printed JSON
      - json/raw: one JSON document per line

FUNCTIONS
      help([member])
            Provides help about this object and its members

      set(optionName, value)
            Sets value of an option.

      set_persist(optionName, value)
            Sets value of an option and stores it in the configuration file.

      unset(optionName)
            Resets value of an option to default.

      unset_persist(optionName)
            Resets value of an option to default and removes it from the
            configuration file.

#@<OUT> shell.parse_uri
NAME
      parse_uri - Utility function to parse a URI string.

SYNTAX
      shell.parse_uri(uri)

WHERE
      uri: a URI string.

RETURNS
      A dictionary containing all the elements contained on the given URI
      string.

DESCRIPTION
      Parses a URI string and returns a dictionary containing an item for each
      found element.

      A basic URI string has the following format:

      [scheme://][user[:password]@]<host[:port]|socket>[/schema][?option=value&option=value...]

      For more details about how a URI is created as well as the returned
      dictionary, use \? connection

#@<OUT> shell.prompt
NAME
      prompt - Utility function to prompt data from the user.

SYNTAX
      shell.prompt(message[, options])

WHERE
      message: a string with the message to be shown to the user.
      options: Dictionary with options that change the function behavior.

RETURNS
      A string value containing the result based on the user input.

DESCRIPTION
      This function allows creating scripts that require interaction with the
      user to gather data.

      The options dictionary may contain the following options:

      - title: a string to identify the prompt.
      - description: a string list with a description of the prompt, each entry
        represents a paragraph.
      - type: a string value to define the prompt type. Supported types
        include: text, password, confirm, select, fileOpen, fileSave,
        directory. Default value: text.
      - defaultValue: defines the default value to be used in case the user
        accepts the prompt without providing custom information. The value of
        this option depends on the prompt type.
      - yes: string value to overwrite the default '&Yes' option on 'confirm'
        prompts.
      - no: string value to overwrite the default '&No' option on 'confirm'
        prompts.
      - alt: string value to define an additional option for 'confirm' prompts.
      - options: string list of options to be used in 'select' prompts.

      General Behavior

      The 'title' option is not used in the Shell but it might be useful for
      better integration with external plugins handling prompts.

      When the 'description' option is provided, each entry will be printed as
      a separate paragraph.

      Once the description is printed, the content of the message parameter
      will be printed and input from the user will be required.

      The value of the 'defaultValue' option and the returned value will depend
      on the 'type' option, as explained on the following sections.

      Open Prompts

      These represent prompts without a pre-defined set of valid answers, the
      prompt types on this category include: text, password, fileOpen, fileSave
      and directory.

      The 'defaultValue' on these prompts can be set to a string to be returned
      by the function if the user replies to the prompt with an empty string,
      if not defined then the prompt will accept and return the empty string.

      The returned value on these prompts will be either the value set on
      'defaultValue' option or the value entered by the user.

      In the case of password type prompts, the data entered by the user will
      not be displayed on the screen.

      Confirm Prompts

      The default behaviour of these prompts if to allow the user answering
      Yes/No questions, however, the default '&Yes' and '&No' options can be
      overridden through the 'yes' and 'no' options.

      An additional option can be added to the prompt by defining the 'alt'
      option.

      The 'yes', 'no' and 'alt' options are used to define the valid answers
      for the prompt. The ampersand (&) symbol can be used to define a single
      character which acts as a shortcut for the user to select the indicated
      answer.

      i.e. using an option like: '&Yes' causes the following to be valid
      answers (case insensitive): 'Yes', '&Yes', 'Y'.

      All the valid answers must be unique within the prompt call.

      If the 'defaultValue' option is defined, it must be set equal to any of
      the valid prompt answers, i.e. if the 'yes', 'no' and 'alt' options are
      not defined, then 'defaultValue' can be set to one of '&Yes', 'Yes', 'Y',
      '&No', 'No' or 'N', case insensitive, otherwise, it must be set to one of
      the valid answers based on the values defined in the 'yes', 'no' or 'alt'
      options.

      This prompt will be shown repeatedly until the user explicitly replies
      with one of the valid answers unless a 'defaultValue' is provided, which
      will be used in case the user replies with an empty answer.

      The returned value will be the label associated to the user provided
      answer.

      i.e. if the prompt is using the default options ('&Yes' and '&No') and
      the user response is 'n' the prompt function will return '&No'.

      Select Prompts

      These prompts allow the user selecting an option from a pre-defined list
      of options.

      To define the list of options to be used in the prompt the 'options'
      option should be used.

      If the 'defaultValue' option is defined, it must be a number representing
      the 1 based index of the option to be selected by default.

      This prompt will be shown repeatedly until the user explicitly replies
      with the 1 based index of the option to be selected unless a default
      option is pre-defined through the 'defaultValue' option.

      The returned value will be the text of the selected option.

#@<OUT> shell.disconnect
NAME
      disconnect - Disconnects the global session.

SYNTAX
      shell.disconnect()

#@<OUT> shell.read_secret
NAME
      read_secret - Reads secret for the given key using the configured helper.

SYNTAX
      shell.read_secret(key[, options])

WHERE
      key: A key of the secret to read.
      options: Dictionary with options for the operation.

RETURNS
      Secret associated with the given key.

DESCRIPTION
      The following options are supported:

      - group: string (default: "generic") - The group of the secret.

      Secret groups

      Every secret belongs to a group, and a key is unique only within its
      group. The group is selected with the group option: either a UUID, or
      "generic", the default group used when no group is given. A function only
      sees the secrets of the group it is given.

      Groups keep the secrets of different applications or users apart, they do
      not protect them from each other: the group of a secret is not secret,
      and anyone who can read the secrets of one group can read the secrets of
      every group.

#@<OUT> shell.reconnect
NAME
      reconnect - Reconnect the global session.

SYNTAX
      shell.reconnect()

#@<OUT> shell.reports
NAME
      reports - Gives access to built-in and user-defined reports.

SYNTAX
      shell.reports

DESCRIPTION
      The 'reports' object provides access to built-in reports.

      All user-defined reports registered using the shell.register_report()
      method are also available here.

      The reports are provided as methods of this object, with names
      corresponding to the names of the available reports.

      All methods have the same signature: Dict report(Session session, List
      argv, Dict options), where:

      - session - Session object used by the report to obtain the data.
      - argv (optional) - Array of strings representing additional arguments.
      - options (optional) - Dictionary with values for various report-specific
        options.

      Each report returns a dictionary with the following keys:

      - report (required) - List of JSON objects containing the report. The
        number and types of items in this list depend on type of the report.

      For more information on a report use: shell.reports.help('report_name').

FUNCTIONS
      help([member])
            Provides help about this object and its members

      query(session, argv)
            Executes the SQL statement given as arguments.

      thread(session[, argv][, options])
            Provides various information regarding the specified thread.

      threads(session[, argv][, options])
            Lists threads that belong to the user who owns the current session.

#@<OUT> shell.register_global
NAME
      register_global - Registers an extension object as a shell global object.

SYNTAX
      shell.register_global(name, object[, definition])

WHERE
      name: The name to be given to the registered global object.
      object: The extension object to be registered as a global object.
      definition: Dictionary containing help information about the object.

DESCRIPTION
      An extension object is created with the shell.create_extension_object
      function. Once registered, the functionality it provides will be
      available for use.

      The name parameter must comply with the following restrictions:

      - It must be a valid scripting identifier.
      - It can not be the name of a built in global object.
      - It can not be the name of a previously registered object.

      The object is available under exactly the name used to register it: no
      naming convention is applied to global objects.

      The definition parameter is a dictionary with help information about the
      object being registered, it allows the following properties:

      - brief: a string with a brief description of the object.
      - details: a list of strings with additional information about the
        object.

      When the object is registered, the help data on the definition parameter
      as well as the object members is made available through the shell built
      in help system. (\?).

#@<OUT> shell.register_report
NAME
      register_report - Registers a new user-defined report.

SYNTAX
      shell.register_report(name, type, report[, description])

WHERE
      name: Name of the registered report.
      type: Type of the registered report, one of: 'list', 'report' or 'print'.
      report: Function to be called when the report is requested.
      description: Dictionary describing the report being registered.

DESCRIPTION
      The name of the report must be unique and a valid scripting identifier. A
      case-insensitive comparison is used to validate the uniqueness.

      The type of the report must be one of: 'list', 'report' or 'print'. This
      option specifies the expected result of calling this report as well as
      the output format if it is invoked using \show or \watch commands.

      The report function is called as Dict report(Session session, List argv,
      Dict options), without the arguments the report does not use, so give
      argv and options default values, such as None, for a function that works
      either way. The arguments are:

      - session - Session object used by the report to obtain the data.
      - argv - Array of strings representing additional arguments, passed only
        if the report accepts arguments or defines options (argc or options in
        the description).
      - options - Dictionary with values for the report-specific options,
        passed only if the report defines options.

      Each report returns a dictionary with the following keys:

      - report (required) - List of JSON objects containing the report. The
        number and types of items in this list depend on type of the report.

      The description dictionary may contain the following optional keys:

      - brief - A string value providing a brief description of the report.
      - details - A list of strings providing a detailed description of the
        report.
      - options - A list of dictionaries describing the options accepted by the
        report. If this is not provided, the report does not accept any
        options.
      - argc - A string representing the number of additional arguments
        accepted by the report. This string can be either: a number specifying
        exact number of arguments, * specifying zero or more arguments, two
        numbers separated by a '-' specifying a range of arguments or a number
        and * separated by a '-' specifying a range of arguments without an
        upper bound. If this is not provided, the report does not accept any
        additional arguments.
      - examples - A list of dictionaries describing the example usage of the
        report.

      The optional options list must hold dictionaries with the following keys:

      - name (string, required) - Name of the option, must be a valid scripting
        identifier. This specifies an option name in the long form (--long)
        when invoking the report using \show or \watch commands or a key name
        of an option when calling this report as a function. Must be unique for
        a report.
      - shortcut (string, optional) - alternate name of the option, must be an
        alphanumeric character. This specifies an option name in the short form
        (-s). The short form of an option can only be used when invoking the
        report using \show or \watch commands, it is not available when calling
        the report as a function. If this key is not specified, option will not
        have a short form. Must be unique for a report.
      - brief (string, optional) - brief description of the option.
      - details (array of strings, optional) - detailed description of the
        option.
      - type (string, optional) - value type of the option. Allowed values are:
        'string', 'bool', 'integer', 'float'. If this key is not specified it
        defaults to 'string'. If type is specified as 'bool', this option is a
        switch: if it is not specified when invoking the report it defaults to
        'false'; if it's specified when invoking the report using \show or
        \watch commands it does not accept any value and defaults to 'true'; if
        it is specified when invoking the report using the function call it
        must have a valid value.
      - required (Boolean, optional) - whether this option is required. If this
        key is not specified, defaults to false. If option is a 'bool' then
        'required' cannot be 'true'.
      - values (list of strings, optional) - list of allowed values. Only
        'string' options may have this key. If this key is not specified, this
        option accepts any values.
      - empty (Boolean, optional) - whether this option accepts empty strings.
        Only 'string' options may have this key. If this key is not specified,
        defaults to false.

      The optional examples list must hold dictionaries with the following
      keys:

      - description (string, required) - Description text of the example.
      - args (list of strings, optional) - List of the arguments used in the
        example.
      - options (dictionary of strings, optional) - Options used in the
        example.

      The type of the report determines the expected result of a report
      invocation:

      - The 'list' report returns a list of lists of values, with the first
        item containing the names of the columns and remaining ones containing
        the rows with values.
      - The 'report' report returns a list with a single item.
      - The 'print' report returns an empty list.

      The type of the report also determines the output form when report is
      called using \show or \watch commands:

      - The 'list' report will be displayed in tabular form (or vertical if
        --vertical option is used).
      - The 'report' report will be displayed in YAML format.
      - The 'print' report will not be formatted by Shell, the report itself
        will print out any output.

      The registered report is can be called using \show or \watch commands in
      any of the scripting modes.

      The registered report is also going to be available as a method of the
      shell.reports object.

      Users may create custom report files in the init.d folder located in the
      Shell configuration path (by default it is ~/.mariadb-shell/init.d in
      Unix and %AppData%\MariaDB\mariadb-shell\init.d in Windows).

?{__have_js}
      Custom reports may be written in either JavaScript or Python. The
      standard file extension for each case should be used to get them properly
      loaded.
?{}
?{not __have_js}
      Custom reports are written in Python, in files with the .py extension.
?{}

      All reports registered in those files using the register_report() method
      will be available when Shell starts.

EXCEPTIONS
      Throws ValueError in the following scenarios:

      - if a report with the same name is already registered.
      - if 'name' of a report is not a valid scripting identifier.
      - if 'type' is not one of: 'list', 'report' or 'print'.
      - if 'name' of a report option is not a valid scripting identifier.
      - if 'name' of a report option is reused in multiple options.
      - if 'shortcut' of a report option is not an alphanumeric character.
      - if 'shortcut' of a report option is reused in multiple options.
      - if 'type' of a report option holds an invalid value.
      - if the 'argc' key of a 'description' dictionary holds an invalid value.

#@<OUT> shell.register_sql_handler
NAME
      register_sql_handler - Registers a custom SQL Handler to intercept and
                             handle matching SQL statements.

SYNTAX
      shell.register_sql_handler(name, description, prefixes, callback)

WHERE
      name: A name that uniquely identifies the SQL handler.
      description: A brief description of the SQL extensions provided by the
                   SQL handler.
      prefixes: List of prefixes to identify the SQL statements to be processed
                by this handler.
      callback: The function to be executed when a statement implemented on
                this SQL handler is identified.

DESCRIPTION
      SQL statements are intercepted in user created sessions and when
      applicable, they are processed using the corresponding SQL Handler.

      User created sessions include the MariaDB Shell Global Session and the
      sessions created with the different API functions available.

      The function provided on the callback parameter is expected to have the
      following signature:

          function(session, sql): [Result]

      The Session used to execute the SQL statement will first identify if a
      specific SQL handler should be used to process it. If that is the case,
      the associated callback will be executed.

      If the function returns a Result object the SQL processing will be
      considered complete; if no data is returned, the Session will proceed to
      execute the SQL statement.

      The selection of a custom SQL handler for execution will be done by
      matching the SQL with the prefixes defined on the handler by ignoring
      leading white spaces and coalescing multiple white spaces between non
      space characters.

      The callback function may return a Result object, which can be created by
      calling shell.create_result.

#@<OUT> shell.list_sql_handlers
NAME
      list_sql_handlers - Lists the name and description of any registered SQL
                          handlers.

SYNTAX
      shell.list_sql_handlers()

RETURNS
      A list with the information of the registered SQL Handlers.

DESCRIPTION
      Each element of the list is a dictionary with the following keys:

      - name
      - description

#@<OUT> shell.set_current_schema
NAME
      set_current_schema - Sets the active schema on the global session.

SYNTAX
      shell.set_current_schema(name)

WHERE
      name: The name of the schema to be set as active.

DESCRIPTION
?{__have_x_protocol}
      Once the schema is set as active, it will be available through the db
      global object.
?{}
?{not __have_x_protocol}
      The active schema is the default schema of the statements run on the
      global session, as after \use.
?{}

#@<OUT> shell.set_session
NAME
      set_session - Sets the global session.

SYNTAX
      shell.set_session(session)

WHERE
      session: The session object to be used as global session.

DESCRIPTION
      Sets the global session using a session from a variable.

#@<OUT> shell.status
NAME
      status - Shows connection status info for the shell.

SYNTAX
      shell.status()

DESCRIPTION
      This shows the same information shown by the \status command.

#@<OUT> shell.print
NAME
      print - Prints text with a specific formatting.

SYNTAX
      shell.print(text[, type])

WHERE
      text: The text to be printed.
      type: Indicator of the formatting to be used in the printing.

DESCRIPTION
      Allowed values for type include: error, warning, info, note and status.

      If no type is provided, the text will be printed as info.

      If an invalid type is provided, the text will be printed info and a
      warning will be logged.

#@<OUT> shell.store_credential
NAME
      store_credential - Stores given credential using the configured helper.

SYNTAX
      shell.store_credential(url[, password])

WHERE
      url: URL of the server for the credential to be stored.
?{not __mariadb_build}
      password: First-factor password string or password dictionary.

DESCRIPTION
      If a required password is not provided, displays a password prompt.

      Passwords supplied in a password dictionary are stored for their
      respective authentication factors.

      If a credential is already in storage, its value is overwritten.

      The URL must have the form user@(host[:port]|socket). A password
      dictionary may contain password, password1, password2, and password3.
?{}
?{__mariadb_build}
      password: Password string or password dictionary.

DESCRIPTION
      If a required password is not provided, displays a password prompt.

      If a credential is already in storage, its value is overwritten.

      The URL must have the form user@(host[:port]|socket). A password
      dictionary may contain password.
?{}

EXCEPTIONS
      Throws ValueError if URL has invalid form.

      Throws RuntimeError in the following scenarios:

      - if configured credential helper is invalid.
      - if storing the credential fails.
#@<OUT> shell.store_secret
NAME
      store_secret - Stores given secret using the configured helper.

SYNTAX
      shell.store_secret(key[, value][, options])

WHERE
      key: A key that uniquely identifies the secret.
      value: Value for the given key.
      options: Dictionary with options for the operation.

DESCRIPTION
      If value is not provided, displays a prompt to enter the secret.

      If secret with the given key is already in the storage, its value is
      overwritten.

      The current helper is set by the credentialStore.helper Shell option.

      The limitations of helpers on allowed characters do not apply to secrets
      stored by store_secret().

      The following options are supported:

      - group: string (default: "generic") - The group to store the secret in.

      Secret groups

      Every secret belongs to a group, and a key is unique only within its
      group. The group is selected with the group option: either a UUID, or
      "generic", the default group used when no group is given. A function only
      sees the secrets of the group it is given.

      Groups keep the secrets of different applications or users apart, they do
      not protect them from each other: the group of a secret is not secret,
      and anyone who can read the secrets of one group can read the secrets of
      every group.

#@<OUT> shell.create_context
NAME
      create_context - Create a shell context wrapper used in multiuser
                       environments. The returned object should be explicitly
                       deleted when no longer needed.

SYNTAX
      shell.create_context(options)

WHERE
      options: Dictionary that holds optional callbacks and additional options.

RETURNS
      ShellContextWrapper Wrapper around context isolating the shell scope.

DESCRIPTION
      This function is meant to be used only inside of the Python in new
      thread. It's creating a scope which will isolate logger, interrupt
      handlers and delegates. All the delegates can run into infinite loop if
      one would try to print to stdout directly from the callback functions.

      - printDelegate: function (default not set) which will be called when
        shell function will need to print something to stdout, expected
        signature: None printDelegate(str, dict).
      - errorDelegate: function (default not set) which will be called when
        shell function will need to print something to stderr, expected
        signature: None errorDelegate(str, dict).
      - diagDelegate: function (default not set) which will be called when
        shell function will need to print something diagnostics, expected
        signature: None diagDelegate(str, dict).
      - promptDelegate: function (default not set) which will be called when
        shell function will need to ask user for input, this should return a
        tuple where first arguments is boolean indicating if user did input
        something, and second is a user input string, expected signature:
        tuple<bool,str> promptDelegate(str, dict, dict).
      - passwordDelegate: function (default not set) which will be called when
        shell function will need to ask user for input, this should return a
        tuple where first arguments is boolean indicating if user did input
        anything, and second is a user input string, expected signature:
        tuple<bool,str> passwordDelegate(str).
      - logFile string which specifies the location for the log file for new
        context. If this is not specified, logs from all threads will be stored
        in the mariadb-shell.log file. If the file cannot be created, and
        exception will be thrown.

#@<OUT> BUG28393119 UNABLE TO GET HELP ON CONNECTION DATA, before session
Information about the data used to create sessions.

Connection Data

The connection data may be specified in the following formats:

- A URI string
- A dictionary with the connection options

A basic URI string has the following format:

[scheme://][user[:password]@]<host[:port]|socket>[/schema][?option=value&option=value...]

Connection Options

The following options are valid for use either in a URI or in a dictionary:

- ssl-mode: The SSL mode to be used in the connection.
- ssl-ca: The path to the X509 certificate authority file in PEM format.
- ssl-capath: The path to the directory that contains the X509 certificate
  authority files in PEM format.
- ssl-cert: The path to the SSL public key certificate file in PEM format.
- ssl-key: The path to the SSL private key file in PEM format.
- ssl-crl: The path to file that contains certificate revocation lists.
- ssl-crlpath: The path of directory that contains certificate revocation list
  files.
?{__mariadb_build}
- ssl-fp: The server certificate's fingerprint, in hexadecimal (SHA-1 to
  SHA-512). Requires TLS, and is checked instead of the certificate authority
  and the host name.
- ssl-fplist: The path to a file with the accepted server certificate
  fingerprints, one per line. Requires TLS, and is checked instead of the
  certificate authority and the host name.
?{}
?{not __mariadb_build}
- ssl-cipher: The list of permissible encryption ciphers for connections that
  use TLS protocols up through TLSv1.2.
?{}
?{__mariadb_build}
- ssl-cipher: The list of permissible encryption ciphers. With OpenSSL, the
  list also selects the TLS v1.3 cipher suites. Cannot be combined with
  tls-ciphersuites.
?{}
- tls-version: List of protocols permitted for secure connections.
?{not __mariadb_build}
- tls-ciphersuites: List of TLS v1.3 ciphers to use.
?{}
?{__mariadb_build}
- tls-ciphersuites: List of TLS v1.3 ciphers to use. Requires OpenSSL.
?{}
?{not __mariadb_build}
- tls-kex: TLS key exchange groups to use. Expects a colon-separated list.
- force-pqc: Require encrypted connections to use a PQC-compatible key
  exchange. Boolean option, default value "false".
- use-pqc-sign: Advertise PQC TLS handshake signature algorithms. Boolean
  option, default value "false".
?{}
- auth-method: Authentication method.
?{__mariadb_build}
- enable-cleartext-plugin: Allow mysql_clear_password, which sends the password
  unencrypted, on a mysql:// connection. Boolean option, default value "false".
?{}
?{not __mariadb_build}
- get-server-public-key: Request public key from the server required for RSA
  key pair-based password exchange. Used by the sha256_password and
  caching_sha2_password authentication plugins on a connection without TLS.
?{}
?{__mariadb_build}
- get-server-public-key: Accepted for compatibility. The public key the server
  requires for RSA key pair-based password exchange is always requested from
  the server, unless server-public-key-path gives a copy of it.
?{}
- server-public-key-path: The path name to a file containing a client-side copy
  of the public key required by the server for RSA key pair-based password
  exchange. Used by the sha256_password and caching_sha2_password
  authentication plugins on a connection without TLS.
- connect-timeout: The connection timeout in milliseconds. If not provided a
  default timeout of 10 seconds will be used. Specifying a value of 0 disables
  the connection timeout.
- compression: Enable compression in client/server protocol.
?{not __mariadb_build}
- compression-algorithms: Use compression algorithm in server/client protocol.
- compression-level: Use this compression level in the client/server protocol.
?{}
?{__mariadb_build}
- compression-level: Use this zstd compression level in the client/server
  protocol.
?{}
- connection-attributes: List of connection attributes to be registered at the
  PERFORMANCE_SCHEMA connection attributes tables.
- local-infile: Enable/disable LOAD DATA LOCAL INFILE.
- init-command: An SQL statement to execute after connecting to the server, and
  again after a reconnection. If it fails, so does the connection.
- net-buffer-length: The buffer size for TCP/IP and socket communication.
?{not __mariadb_build}
- plugin-authentication-kerberos-client-mode: (Windows) Allows defining the
  kerberos client mode (SSPI, GSSAPI) when using kerberos authentication.
- plugin-authentication-webauthn-device: Non-negative integer selecting the
  authentication device used for client side webauthn authentication.
- register-factor: Specifies authentication factors for which device
  registration needs to be done.
- plugin-authentication-webauthn-client-preserve-privacy: Boolean that enables
  the use of discoverable credentials for client side webauthn authentication.
- oci-config-file: Allows defining the OCI configuration file for OCI
  authentication.
- authentication-oci-client-config-profile: Allows defining the OCI profile
  used from the configuration for client side OCI authentication.
- authentication-openid-connect-client-id-token-file: Allows defining the file
  path to an OpenId Connect authorization token file when using OpenId Connect
  authentication.
?{}
- client-interactive: Enable/disable interactive mode for the session.
- can-handle-expired-passwords: Enable handling of expired account passwords.

When these options are defined in a URI, their values must be URL encoded.

The following options are also valid when a dictionary is used:

Base Connection Options

- uri: a URI string.
- scheme: the protocol to be used on the connection.
- user: the user name to be used on the connection.
?{not __mariadb_build}
- password: the password for the first authentication factor. If omitted or set
  to null, a stored first-factor password is used if available; otherwise, it
  is prompted for.
- no-password: if true, sets an empty first-factor password and prevents
  prompting for it.
- password1: alias for password. Takes precedence over password. If set to
  null, a stored first-factor password is used if available; otherwise, it is
  prompted for.
- password2: the password for the second authentication factor. If omitted, no
  password is requested for this factor. If set to null, a stored second-factor
  password is used if available; otherwise, it is prompted for.
- password3: the password for the third authentication factor. If omitted, no
  password is requested for this factor. If set to null, a stored third-factor
  password is used if available; otherwise, it is prompted for.
?{}
?{__mariadb_build}
- password: the password. If omitted or set to null, a stored password is used
  if available; otherwise, it is prompted for.
- no-password: if true, sets an empty password and prevents prompting for it.
?{}
- host: the hostname or IP address to be used on the connection.
- port: the port to be used in a TCP connection.
- socket: the socket file name to be used on a connection through unix sockets.
- schema: the schema to be selected once the connection is done.

SSH Tunnel Connection Options

- ssh: a SSHURI string used when SSH tunnel is required.
- ssh-password: the password the be used on the SSH connection.
- ssh-identity-file: the key file to be used on the SSH connection.
- ssh-identity-file-password: the SSH key file password.
- ssh-config-file: the SSH configuration file, default is the value of
  shell.options['ssh.configFile']

ATTENTION: The connection options have precedence over options specified in the
           connection options uri

The connection options are case insensitive and can only be defined once.

If an option is defined more than once, an error will be generated.

The options specified in the connection data determine the type of connection
to be used.

The scheme option defines the protocol to be used on the connection, the
following are the accepted values:

?{not __mariadb_build}
- mysql: for connections using the MySQL protocol.
?{}
?{__mariadb_build}
- mariadb: for connections using the MariaDB client-server protocol, the
  default.
- mysql: the same as mariadb, so that URIs written for MySQL Shell keep
  working.

Either scheme takes the +ssh extension, as in mariadb+ssh://user@host, to
connect through an SSH tunnel to that host. The ssh-* options of the URI then
configure the tunnel.
?{}
?{__have_x_protocol}
- mysqlx: for connections using the X protocol.

If no protocol is specified in the connection data, the shell will first
attempt connecting using the X protocol, if the connection fails it will then
try to connect using the MySQL protocol.
?{}

In general, the Shell connects to the server using TCP connections, unless the
?{not __mariadb_build}
connection data contains the options required to create a Unix-domain socket,
Windows named pipe, or Windows shared memory connection.
?{}
?{__mariadb_build}
connection data contains the options required to create a Unix-domain socket or
Windows named pipe connection.
?{}

Unix-domain Socket Connections

To connect to a local MariaDB server using a Unix-domain socket, the host must
be set to 'localhost', no port number should be provided and the socket path
should be provided.

?{__have_x_protocol}
When using the MySQL protocol, the socket path might not be provided, in such
case a default path for the socket file will be used.
?{}
?{not __have_x_protocol}
With a mariadb:// or mysql:// URI for localhost and no port, the socket path
can be left out; the default socket file is then used.
?{}

When using a connection dictionary, the socket path is set as the value for the
socket option.

When using a URI, the socket path must be URL encoded as follows:

- user@/path%2Fto%2Fsocket.sock
- user@./path%2Fto%2Fsocket.sock
- user@../path%2Fto%2Fsocket.sock

It is possible to skip the URL encoding by enclosing the socket path in
parenthesis:

- user@(/path/to/socket.sock)
- user@(./path/to/socket.sock)
- user@(../path/to/socket.sock)

Windows Named Pipe Connections

To connect to MariaDB server using a named pipe the host must be set to '.', no
port number should be provided.

If the pipe name is not provided the default pipe name will be used: MySQL.

When using a connection dictionary, the named pipe name is set as the value for
the socket option.

When using a URI, if the named pipe has invalid characters for a URL, they must
be URL encoded. URL encoding can be skipped by enclosing the pipe name in
parenthesis:

- user@\\.\named.pipe
- user@(\\.\named.pipe)

?{__have_x_protocol}
Named pipe connections are only supported on the MySQL protocol.

Windows Shared Memory Connections

Shared memory connections are only allowed if the server has shared memory
connections enabled using the default shared memory base name: MySQL.

To connect to a local MariaDB server using shared memory the host should be set
to 'localhost' and no port should be provided.

If the server does not have shared memory connections enabled using the default
base name, the connection will be done using TCP.

Shared memory connections are only supported on the MySQL protocol.
?{}
?{not __have_x_protocol}
Windows Shared Memory Connections

MariaDB Shell doesn't make shared memory connections: a local connection
without a socket or a named pipe uses TCP, even when the server has shared
memory connections enabled.
?{}

SSL Mode

The ssl-mode option accepts the following values:

- DISABLED
- PREFERRED
- REQUIRED
- VERIFY_CA
- VERIFY_IDENTITY

?{__mariadb_build}
With a mariadb:// URI, or none, the default requires TLS and verifies the
server certificate, as the mariadb client does. PREFERRED and REQUIRED are not
modes of that client: they fall back, with a warning, to the default and to TLS
without a certificate check. With a mysql:// URI, the default is PREFERRED, as
in MySQL Shell.

?{}
TLS Version

?{__mariadb_build}
The tls-version option accepts TLSv1.2, TLSv1.3, or both, separated by a comma,
in any letter case. TLSv1.0 and TLSv1.1 in a list are ignored with a warning;
any other value makes the connection fail.
?{}
?{not __mariadb_build}
The tls-version option accepts values in the following format: TLSv<version>,
e.g. TLSv1.2, TLSv1.3.
?{}

Authentication method

?{__have_x_protocol}
In case of classic session, this is the name of the authentication plugin to
use, i.e. caching_sha2_password.

In case of X protocol session, it should be one of:

- AUTO,
- FROM_CAPABILITIES,
- FALLBACK,
- MYSQL41,
- PLAIN,
- SHA256_MEMORY.
?{}
?{not __have_x_protocol}
The name of the authentication plugin the login starts with, for example
client_ed25519. The server can switch the login to another plugin.
?{}

Connection Compression

?{not __mariadb_build}
Connection compression is governed by following connection options:
"compression", "compression-algorithms", and "compression-level".

"compression" accepts following values:

- REQUIRED: connection will only be made when compression negotiation is
  succesful.
- PREFERRED: (default for X protocol connections) shell will attempt to
  establish connection with compression enabled, but if compression negotiation
  fails, connection will be established without compression.
- DISABLED: (defalut for classic protocol connections) connection will be
  established without compression.

For convenience "compression" also accepts Boolean: 'True', 'False', '1', and
'0' values which map to REQUIRED and DISABLED respectively.

"compression-algorithms" expects comma separated list of algorithms. Supported
algorithms include:

- zstd
- zlib
- lz4 (X protocol only)
- uncompressed - special value, which if it appears in the list, causes
  connection to succeed even if compression negotiation fails.

If "compression" connection option is not defined, its value will be deduced
from "compression-algorithms" value when it is provided.

"compression-level" expects an integer value. Valid range depends on the
compression algorithm and server configuration, but generally following is
expected:

- zstd: 1-22 (default 3)
- zlib: 1-9 (default 3), supported only by X protocol
- lz4: 0-16 (default 2), supported only by X protocol.
?{}
?{__mariadb_build}
Connection compression is governed by the "compression" and "compression-level"
connection options. Compressed connections use zstd when the server supports it
(MySQL 8.0.18 and later), and zlib otherwise (MariaDB servers).

"compression" accepts following values:

- REQUIRED: connection will only be made when the server supports compression.
- PREFERRED: shell will attempt to establish connection with compression
  enabled, but if the server does not support it, connection will be
  established without compression.
- DISABLED: (default) connection will be established without compression.

For convenience "compression" also accepts Boolean: 'True', 'False', '1', and
'0' values which map to REQUIRED and DISABLED respectively.

"compression-level" expects an integer from 1 to 20 (default 3): the zstd level
the server compresses its data with. It has no effect on zlib. If "compression"
is not defined, a "compression-level" turns compression on.
?{}

Connection Attributes

Connection attributes are key-value pairs to be sent to the server at connect
time. They are stored at the following PERFORMANCE_SCHEMA tables:

- session_account_connect_attrs: attributes for the current session, and other
  sessions associated with the session account.
- session_connect_attrs: attributes for all sessions.

These attributes should be defined when creating a session and are immutable
during the life-time of the session.

To define connection attributes on a URI, the connection-attributes should be
defined as part of the URI as follows:

root@localhost:port/schema?connection-attributes=[att1=value1,att2=val2,...]

Note that the characters used for the attribute name and value must follow the
URI standard, this is, if the character is not allowed it must be percent
encoded.

To define connection attributes when creating a session using a dictionary the
connection-attributes option should be defined, its value can be set in the
following formats:

- Array of "key=value" pairs.
- Dictionary containing the key-value pairs.

Note that the connection-attribute values are expected to be strings, if other
data type is used in the dictionary, the string representation of the used data
will be stored on the database.

URL Encoding

URL encoded values only accept alphanumeric characters and the next symbols:
-._~!$'()*+;

Any other character must be URL encoded.

URL encoding is done by replacing the character being encoded by the sequence:
%XX

Where XX is the hexadecimal ASCII value of the character being encoded.

If host is a literal IPv6 address it should be enclosed in "[" and "]"
characters.

If host is a literal IPv6 address with zone ID, the '%' character separating
address from the zone ID needs to be URL encoded.
#@<OUT> BUG28393119 UNABLE TO GET HELP ON CONNECTION DATA, after session
Information about the data used to create sessions.

Connection Data

The connection data may be specified in the following formats:

- A URI string
- A dictionary with the connection options

A basic URI string has the following format:

[scheme://][user[:password]@]<host[:port]|socket>[/schema][?option=value&option=value...]

Connection Options

The following options are valid for use either in a URI or in a dictionary:

- ssl-mode: The SSL mode to be used in the connection.
- ssl-ca: The path to the X509 certificate authority file in PEM format.
- ssl-capath: The path to the directory that contains the X509 certificate
  authority files in PEM format.
- ssl-cert: The path to the SSL public key certificate file in PEM format.
- ssl-key: The path to the SSL private key file in PEM format.
- ssl-crl: The path to file that contains certificate revocation lists.
- ssl-crlpath: The path of directory that contains certificate revocation list
  files.
?{__mariadb_build}
- ssl-fp: The server certificate's fingerprint, in hexadecimal (SHA-1 to
  SHA-512). Requires TLS, and is checked instead of the certificate authority
  and the host name.
- ssl-fplist: The path to a file with the accepted server certificate
  fingerprints, one per line. Requires TLS, and is checked instead of the
  certificate authority and the host name.
?{}
?{not __mariadb_build}
- ssl-cipher: The list of permissible encryption ciphers for connections that
  use TLS protocols up through TLSv1.2.
?{}
?{__mariadb_build}
- ssl-cipher: The list of permissible encryption ciphers. With OpenSSL, the
  list also selects the TLS v1.3 cipher suites. Cannot be combined with
  tls-ciphersuites.
?{}
- tls-version: List of protocols permitted for secure connections.
?{not __mariadb_build}
- tls-ciphersuites: List of TLS v1.3 ciphers to use.
?{}
?{__mariadb_build}
- tls-ciphersuites: List of TLS v1.3 ciphers to use. Requires OpenSSL.
?{}
?{not __mariadb_build}
- tls-kex: TLS key exchange groups to use. Expects a colon-separated list.
- force-pqc: Require encrypted connections to use a PQC-compatible key
  exchange. Boolean option, default value "false".
- use-pqc-sign: Advertise PQC TLS handshake signature algorithms. Boolean
  option, default value "false".
?{}
- auth-method: Authentication method.
?{__mariadb_build}
- enable-cleartext-plugin: Allow mysql_clear_password, which sends the password
  unencrypted, on a mysql:// connection. Boolean option, default value "false".
?{}
?{not __mariadb_build}
- get-server-public-key: Request public key from the server required for RSA
  key pair-based password exchange. Used by the sha256_password and
  caching_sha2_password authentication plugins on a connection without TLS.
?{}
?{__mariadb_build}
- get-server-public-key: Accepted for compatibility. The public key the server
  requires for RSA key pair-based password exchange is always requested from
  the server, unless server-public-key-path gives a copy of it.
?{}
- server-public-key-path: The path name to a file containing a client-side copy
  of the public key required by the server for RSA key pair-based password
  exchange. Used by the sha256_password and caching_sha2_password
  authentication plugins on a connection without TLS.
- connect-timeout: The connection timeout in milliseconds. If not provided a
  default timeout of 10 seconds will be used. Specifying a value of 0 disables
  the connection timeout.
- compression: Enable compression in client/server protocol.
?{not __mariadb_build}
- compression-algorithms: Use compression algorithm in server/client protocol.
- compression-level: Use this compression level in the client/server protocol.
?{}
?{__mariadb_build}
- compression-level: Use this zstd compression level in the client/server
  protocol.
?{}
- connection-attributes: List of connection attributes to be registered at the
  PERFORMANCE_SCHEMA connection attributes tables.
- local-infile: Enable/disable LOAD DATA LOCAL INFILE.
- init-command: An SQL statement to execute after connecting to the server, and
  again after a reconnection. If it fails, so does the connection.
- net-buffer-length: The buffer size for TCP/IP and socket communication.
?{not __mariadb_build}
- plugin-authentication-kerberos-client-mode: (Windows) Allows defining the
  kerberos client mode (SSPI, GSSAPI) when using kerberos authentication.
- plugin-authentication-webauthn-device: Non-negative integer selecting the
  authentication device used for client side webauthn authentication.
- register-factor: Specifies authentication factors for which device
  registration needs to be done.
- plugin-authentication-webauthn-client-preserve-privacy: Boolean that enables
  the use of discoverable credentials for client side webauthn authentication.
- oci-config-file: Allows defining the OCI configuration file for OCI
  authentication.
- authentication-oci-client-config-profile: Allows defining the OCI profile
  used from the configuration for client side OCI authentication.
- authentication-openid-connect-client-id-token-file: Allows defining the file
  path to an OpenId Connect authorization token file when using OpenId Connect
  authentication.
?{}
- client-interactive: Enable/disable interactive mode for the session.
- can-handle-expired-passwords: Enable handling of expired account passwords.

When these options are defined in a URI, their values must be URL encoded.

The following options are also valid when a dictionary is used:

Base Connection Options

- uri: a URI string.
- scheme: the protocol to be used on the connection.
- user: the user name to be used on the connection.
?{not __mariadb_build}
- password: the password for the first authentication factor. If omitted or set
  to null, a stored first-factor password is used if available; otherwise, it
  is prompted for.
- no-password: if true, sets an empty first-factor password and prevents
  prompting for it.
- password1: alias for password. Takes precedence over password. If set to
  null, a stored first-factor password is used if available; otherwise, it is
  prompted for.
- password2: the password for the second authentication factor. If omitted, no
  password is requested for this factor. If set to null, a stored second-factor
  password is used if available; otherwise, it is prompted for.
- password3: the password for the third authentication factor. If omitted, no
  password is requested for this factor. If set to null, a stored third-factor
  password is used if available; otherwise, it is prompted for.
?{}
?{__mariadb_build}
- password: the password. If omitted or set to null, a stored password is used
  if available; otherwise, it is prompted for.
- no-password: if true, sets an empty password and prevents prompting for it.
?{}
- host: the hostname or IP address to be used on the connection.
- port: the port to be used in a TCP connection.
- socket: the socket file name to be used on a connection through unix sockets.
- schema: the schema to be selected once the connection is done.

SSH Tunnel Connection Options

- ssh: a SSHURI string used when SSH tunnel is required.
- ssh-password: the password the be used on the SSH connection.
- ssh-identity-file: the key file to be used on the SSH connection.
- ssh-identity-file-password: the SSH key file password.
- ssh-config-file: the SSH configuration file, default is the value of
  shell.options['ssh.configFile']

ATTENTION: The connection options have precedence over options specified in the
           connection options uri

The connection options are case insensitive and can only be defined once.

If an option is defined more than once, an error will be generated.

The options specified in the connection data determine the type of connection
to be used.

The scheme option defines the protocol to be used on the connection, the
following are the accepted values:

?{not __mariadb_build}
- mysql: for connections using the MySQL protocol.
?{}
?{__mariadb_build}
- mariadb: for connections using the MariaDB client-server protocol, the
  default.
- mysql: the same as mariadb, so that URIs written for MySQL Shell keep
  working.

Either scheme takes the +ssh extension, as in mariadb+ssh://user@host, to
connect through an SSH tunnel to that host. The ssh-* options of the URI then
configure the tunnel.
?{}
?{__have_x_protocol}
- mysqlx: for connections using the X protocol.

If no protocol is specified in the connection data, the shell will first
attempt connecting using the X protocol, if the connection fails it will then
try to connect using the MySQL protocol.
?{}

In general, the Shell connects to the server using TCP connections, unless the
?{not __mariadb_build}
connection data contains the options required to create a Unix-domain socket,
Windows named pipe, or Windows shared memory connection.
?{}
?{__mariadb_build}
connection data contains the options required to create a Unix-domain socket or
Windows named pipe connection.
?{}

Unix-domain Socket Connections

To connect to a local MariaDB server using a Unix-domain socket, the host must
be set to 'localhost', no port number should be provided and the socket path
should be provided.

?{__have_x_protocol}
When using the MySQL protocol, the socket path might not be provided, in such
case a default path for the socket file will be used.
?{}
?{not __have_x_protocol}
With a mariadb:// or mysql:// URI for localhost and no port, the socket path
can be left out; the default socket file is then used.
?{}

When using a connection dictionary, the socket path is set as the value for the
socket option.

When using a URI, the socket path must be URL encoded as follows:

- user@/path%2Fto%2Fsocket.sock
- user@./path%2Fto%2Fsocket.sock
- user@../path%2Fto%2Fsocket.sock

It is possible to skip the URL encoding by enclosing the socket path in
parenthesis:

- user@(/path/to/socket.sock)
- user@(./path/to/socket.sock)
- user@(../path/to/socket.sock)

Windows Named Pipe Connections

To connect to MariaDB server using a named pipe the host must be set to '.', no
port number should be provided.

If the pipe name is not provided the default pipe name will be used: MySQL.

When using a connection dictionary, the named pipe name is set as the value for
the socket option.

When using a URI, if the named pipe has invalid characters for a URL, they must
be URL encoded. URL encoding can be skipped by enclosing the pipe name in
parenthesis:

- user@\\.\named.pipe
- user@(\\.\named.pipe)

?{__have_x_protocol}
Named pipe connections are only supported on the MySQL protocol.

Windows Shared Memory Connections

Shared memory connections are only allowed if the server has shared memory
connections enabled using the default shared memory base name: MySQL.

To connect to a local MariaDB server using shared memory the host should be set
to 'localhost' and no port should be provided.

If the server does not have shared memory connections enabled using the default
base name, the connection will be done using TCP.

Shared memory connections are only supported on the MySQL protocol.
?{}
?{not __have_x_protocol}
Windows Shared Memory Connections

MariaDB Shell doesn't make shared memory connections: a local connection
without a socket or a named pipe uses TCP, even when the server has shared
memory connections enabled.
?{}

SSL Mode

The ssl-mode option accepts the following values:

- DISABLED
- PREFERRED
- REQUIRED
- VERIFY_CA
- VERIFY_IDENTITY

?{__mariadb_build}
With a mariadb:// URI, or none, the default requires TLS and verifies the
server certificate, as the mariadb client does. PREFERRED and REQUIRED are not
modes of that client: they fall back, with a warning, to the default and to TLS
without a certificate check. With a mysql:// URI, the default is PREFERRED, as
in MySQL Shell.

?{}
TLS Version

?{__mariadb_build}
The tls-version option accepts TLSv1.2, TLSv1.3, or both, separated by a comma,
in any letter case. TLSv1.0 and TLSv1.1 in a list are ignored with a warning;
any other value makes the connection fail.
?{}
?{not __mariadb_build}
The tls-version option accepts values in the following format: TLSv<version>,
e.g. TLSv1.2, TLSv1.3.
?{}

Authentication method

?{__have_x_protocol}
In case of classic session, this is the name of the authentication plugin to
use, i.e. caching_sha2_password.

In case of X protocol session, it should be one of:

- AUTO,
- FROM_CAPABILITIES,
- FALLBACK,
- MYSQL41,
- PLAIN,
- SHA256_MEMORY.
?{}
?{not __have_x_protocol}
The name of the authentication plugin the login starts with, for example
client_ed25519. The server can switch the login to another plugin.
?{}

Connection Compression

?{not __mariadb_build}
Connection compression is governed by following connection options:
"compression", "compression-algorithms", and "compression-level".

"compression" accepts following values:

- REQUIRED: connection will only be made when compression negotiation is
  succesful.
- PREFERRED: (default for X protocol connections) shell will attempt to
  establish connection with compression enabled, but if compression negotiation
  fails, connection will be established without compression.
- DISABLED: (defalut for classic protocol connections) connection will be
  established without compression.

For convenience "compression" also accepts Boolean: 'True', 'False', '1', and
'0' values which map to REQUIRED and DISABLED respectively.

"compression-algorithms" expects comma separated list of algorithms. Supported
algorithms include:

- zstd
- zlib
- lz4 (X protocol only)
- uncompressed - special value, which if it appears in the list, causes
  connection to succeed even if compression negotiation fails.

If "compression" connection option is not defined, its value will be deduced
from "compression-algorithms" value when it is provided.

"compression-level" expects an integer value. Valid range depends on the
compression algorithm and server configuration, but generally following is
expected:

- zstd: 1-22 (default 3)
- zlib: 1-9 (default 3), supported only by X protocol
- lz4: 0-16 (default 2), supported only by X protocol.
?{}
?{__mariadb_build}
Connection compression is governed by the "compression" and "compression-level"
connection options. Compressed connections use zstd when the server supports it
(MySQL 8.0.18 and later), and zlib otherwise (MariaDB servers).

"compression" accepts following values:

- REQUIRED: connection will only be made when the server supports compression.
- PREFERRED: shell will attempt to establish connection with compression
  enabled, but if the server does not support it, connection will be
  established without compression.
- DISABLED: (default) connection will be established without compression.

For convenience "compression" also accepts Boolean: 'True', 'False', '1', and
'0' values which map to REQUIRED and DISABLED respectively.

"compression-level" expects an integer from 1 to 20 (default 3): the zstd level
the server compresses its data with. It has no effect on zlib. If "compression"
is not defined, a "compression-level" turns compression on.
?{}

Connection Attributes

Connection attributes are key-value pairs to be sent to the server at connect
time. They are stored at the following PERFORMANCE_SCHEMA tables:

- session_account_connect_attrs: attributes for the current session, and other
  sessions associated with the session account.
- session_connect_attrs: attributes for all sessions.

These attributes should be defined when creating a session and are immutable
during the life-time of the session.

To define connection attributes on a URI, the connection-attributes should be
defined as part of the URI as follows:

root@localhost:port/schema?connection-attributes=[att1=value1,att2=val2,...]

Note that the characters used for the attribute name and value must follow the
URI standard, this is, if the character is not allowed it must be percent
encoded.

To define connection attributes when creating a session using a dictionary the
connection-attributes option should be defined, its value can be set in the
following formats:

- Array of "key=value" pairs.
- Dictionary containing the key-value pairs.

Note that the connection-attribute values are expected to be strings, if other
data type is used in the dictionary, the string representation of the used data
will be stored on the database.

URL Encoding

URL encoded values only accept alphanumeric characters and the next symbols:
-._~!$'()*+;

Any other character must be URL encoded.

URL encoding is done by replacing the character being encoded by the sequence:
%XX

Where XX is the hexadecimal ASCII value of the character being encoded.

If host is a literal IPv6 address it should be enclosed in "[" and "]"
characters.

If host is a literal IPv6 address with zone ID, the '%' character separating
address from the zone ID needs to be URL encoded.

?{sandbox.vendor() == "MySQL"}
SEE ALSO

Additional entries were found matching connection

The following topics were found at the SQL Syntax category:

- ALTER TABLE
- CREATE TABLE
?{}
?{(VER(>=5.7.27) and VER(<8.0.0)) or VER(>=8.0.17) and sandbox.vendor() == "MySQL"}
- DESC
- DESCRIBE
?{}
?{sandbox.vendor() == "MySQL"}
- EXPLAIN
- KILL

For help on a specific topic use: \? <topic>

e.g.: \? ALTER TABLE
?{}

#@<OUT> Help on connection attributes
Connection Attributes

Connection attributes are key-value pairs to be sent to the server at connect
time. They are stored at the following PERFORMANCE_SCHEMA tables:

- session_account_connect_attrs: attributes for the current session, and other
  sessions associated with the session account.
- session_connect_attrs: attributes for all sessions.

These attributes should be defined when creating a session and are immutable
during the life-time of the session.

To define connection attributes on a URI, the connection-attributes should be
defined as part of the URI as follows:

root@localhost:port/schema?connection-attributes=[att1=value1,att2=val2,...]

Note that the characters used for the attribute name and value must follow the
URI standard, this is, if the character is not allowed it must be percent
encoded.

To define connection attributes when creating a session using a dictionary the
connection-attributes option should be defined, its value can be set in the
following formats:

- Array of "key=value" pairs.
- Dictionary containing the key-value pairs.

Note that the connection-attribute values are expected to be strings, if other
data type is used in the dictionary, the string representation of the used data
will be stored on the database.

#@<OUT> Help on connection compression
Connection Compression

?{not __mariadb_build}
Connection compression is governed by following connection options:
"compression", "compression-algorithms", and "compression-level".

"compression" accepts following values:

- REQUIRED: connection will only be made when compression negotiation is
  succesful.
- PREFERRED: (default for X protocol connections) shell will attempt to
  establish connection with compression enabled, but if compression negotiation
  fails, connection will be established without compression.
- DISABLED: (defalut for classic protocol connections) connection will be
  established without compression.

For convenience "compression" also accepts Boolean: 'True', 'False', '1', and
'0' values which map to REQUIRED and DISABLED respectively.

"compression-algorithms" expects comma separated list of algorithms. Supported
algorithms include:

- zstd
- zlib
- lz4 (X protocol only)
- uncompressed - special value, which if it appears in the list, causes
  connection to succeed even if compression negotiation fails.

If "compression" connection option is not defined, its value will be deduced
from "compression-algorithms" value when it is provided.

"compression-level" expects an integer value. Valid range depends on the
compression algorithm and server configuration, but generally following is
expected:

- zstd: 1-22 (default 3)
- zlib: 1-9 (default 3), supported only by X protocol
- lz4: 0-16 (default 2), supported only by X protocol.
?{}
?{__mariadb_build}
Connection compression is governed by the "compression" and "compression-level"
connection options. Compressed connections use zstd when the server supports it
(MySQL 8.0.18 and later), and zlib otherwise (MariaDB servers).

"compression" accepts following values:

- REQUIRED: connection will only be made when the server supports compression.
- PREFERRED: shell will attempt to establish connection with compression
  enabled, but if the server does not support it, connection will be
  established without compression.
- DISABLED: (default) connection will be established without compression.

For convenience "compression" also accepts Boolean: 'True', 'False', '1', and
'0' values which map to REQUIRED and DISABLED respectively.

"compression-level" expects an integer from 1 to 20 (default 3): the zstd level
the server compresses its data with. It has no effect on zlib. If "compression"
is not defined, a "compression-level" turns compression on.
?{}

#@<OUT> Help on connection options
Connection Options

The following options are valid for use either in a URI or in a dictionary:

- ssl-mode: The SSL mode to be used in the connection.
- ssl-ca: The path to the X509 certificate authority file in PEM format.
- ssl-capath: The path to the directory that contains the X509 certificate
  authority files in PEM format.
- ssl-cert: The path to the SSL public key certificate file in PEM format.
- ssl-key: The path to the SSL private key file in PEM format.
- ssl-crl: The path to file that contains certificate revocation lists.
- ssl-crlpath: The path of directory that contains certificate revocation list
  files.
?{__mariadb_build}
- ssl-fp: The server certificate's fingerprint, in hexadecimal (SHA-1 to
  SHA-512). Requires TLS, and is checked instead of the certificate authority
  and the host name.
- ssl-fplist: The path to a file with the accepted server certificate
  fingerprints, one per line. Requires TLS, and is checked instead of the
  certificate authority and the host name.
?{}
?{not __mariadb_build}
- ssl-cipher: The list of permissible encryption ciphers for connections that
  use TLS protocols up through TLSv1.2.
?{}
?{__mariadb_build}
- ssl-cipher: The list of permissible encryption ciphers. With OpenSSL, the
  list also selects the TLS v1.3 cipher suites. Cannot be combined with
  tls-ciphersuites.
?{}
- tls-version: List of protocols permitted for secure connections.
?{not __mariadb_build}
- tls-ciphersuites: List of TLS v1.3 ciphers to use.
?{}
?{__mariadb_build}
- tls-ciphersuites: List of TLS v1.3 ciphers to use. Requires OpenSSL.
?{}
?{not __mariadb_build}
- tls-kex: TLS key exchange groups to use. Expects a colon-separated list.
- force-pqc: Require encrypted connections to use a PQC-compatible key
  exchange. Boolean option, default value "false".
- use-pqc-sign: Advertise PQC TLS handshake signature algorithms. Boolean
  option, default value "false".
?{}
- auth-method: Authentication method.
?{__mariadb_build}
- enable-cleartext-plugin: Allow mysql_clear_password, which sends the password
  unencrypted, on a mysql:// connection. Boolean option, default value "false".
?{}
?{not __mariadb_build}
- get-server-public-key: Request public key from the server required for RSA
  key pair-based password exchange. Used by the sha256_password and
  caching_sha2_password authentication plugins on a connection without TLS.
?{}
?{__mariadb_build}
- get-server-public-key: Accepted for compatibility. The public key the server
  requires for RSA key pair-based password exchange is always requested from
  the server, unless server-public-key-path gives a copy of it.
?{}
- server-public-key-path: The path name to a file containing a client-side copy
  of the public key required by the server for RSA key pair-based password
  exchange. Used by the sha256_password and caching_sha2_password
  authentication plugins on a connection without TLS.
- connect-timeout: The connection timeout in milliseconds. If not provided a
  default timeout of 10 seconds will be used. Specifying a value of 0 disables
  the connection timeout.
- compression: Enable compression in client/server protocol.
?{not __mariadb_build}
- compression-algorithms: Use compression algorithm in server/client protocol.
- compression-level: Use this compression level in the client/server protocol.
?{}
?{__mariadb_build}
- compression-level: Use this zstd compression level in the client/server
  protocol.
?{}
- connection-attributes: List of connection attributes to be registered at the
  PERFORMANCE_SCHEMA connection attributes tables.
- local-infile: Enable/disable LOAD DATA LOCAL INFILE.
- init-command: An SQL statement to execute after connecting to the server, and
  again after a reconnection. If it fails, so does the connection.
- net-buffer-length: The buffer size for TCP/IP and socket communication.
?{not __mariadb_build}
- plugin-authentication-kerberos-client-mode: (Windows) Allows defining the
  kerberos client mode (SSPI, GSSAPI) when using kerberos authentication.
- plugin-authentication-webauthn-device: Non-negative integer selecting the
  authentication device used for client side webauthn authentication.
- register-factor: Specifies authentication factors for which device
  registration needs to be done.
- plugin-authentication-webauthn-client-preserve-privacy: Boolean that enables
  the use of discoverable credentials for client side webauthn authentication.
- oci-config-file: Allows defining the OCI configuration file for OCI
  authentication.
- authentication-oci-client-config-profile: Allows defining the OCI profile
  used from the configuration for client side OCI authentication.
- authentication-openid-connect-client-id-token-file: Allows defining the file
  path to an OpenId Connect authorization token file when using OpenId Connect
  authentication.
?{}
- client-interactive: Enable/disable interactive mode for the session.
- can-handle-expired-passwords: Enable handling of expired account passwords.

When these options are defined in a URI, their values must be URL encoded.

The following options are also valid when a dictionary is used:

Base Connection Options

- uri: a URI string.
- scheme: the protocol to be used on the connection.
- user: the user name to be used on the connection.
?{not __mariadb_build}
- password: the password for the first authentication factor. If omitted or set
  to null, a stored first-factor password is used if available; otherwise, it
  is prompted for.
- no-password: if true, sets an empty first-factor password and prevents
  prompting for it.
- password1: alias for password. Takes precedence over password. If set to
  null, a stored first-factor password is used if available; otherwise, it is
  prompted for.
- password2: the password for the second authentication factor. If omitted, no
  password is requested for this factor. If set to null, a stored second-factor
  password is used if available; otherwise, it is prompted for.
- password3: the password for the third authentication factor. If omitted, no
  password is requested for this factor. If set to null, a stored third-factor
  password is used if available; otherwise, it is prompted for.
?{}
?{__mariadb_build}
- password: the password. If omitted or set to null, a stored password is used
  if available; otherwise, it is prompted for.
- no-password: if true, sets an empty password and prevents prompting for it.
?{}
- host: the hostname or IP address to be used on the connection.
- port: the port to be used in a TCP connection.
- socket: the socket file name to be used on a connection through unix sockets.
- schema: the schema to be selected once the connection is done.

SSH Tunnel Connection Options

- ssh: a SSHURI string used when SSH tunnel is required.
- ssh-password: the password the be used on the SSH connection.
- ssh-identity-file: the key file to be used on the SSH connection.
- ssh-identity-file-password: the SSH key file password.
- ssh-config-file: the SSH configuration file, default is the value of
  shell.options['ssh.configFile']

ATTENTION: The connection options have precedence over options specified in the
           connection options uri

The connection options are case insensitive and can only be defined once.

If an option is defined more than once, an error will be generated.
#@<OUT> Help on connection types
The options specified in the connection data determine the type of connection
to be used.

The scheme option defines the protocol to be used on the connection, the
following are the accepted values:

?{not __mariadb_build}
- mysql: for connections using the MySQL protocol.
?{}
?{__mariadb_build}
- mariadb: for connections using the MariaDB client-server protocol, the
  default.
- mysql: the same as mariadb, so that URIs written for MySQL Shell keep
  working.

Either scheme takes the +ssh extension, as in mariadb+ssh://user@host, to
connect through an SSH tunnel to that host. The ssh-* options of the URI then
configure the tunnel.
?{}
?{__have_x_protocol}
- mysqlx: for connections using the X protocol.

If no protocol is specified in the connection data, the shell will first
attempt connecting using the X protocol, if the connection fails it will then
try to connect using the MySQL protocol.
?{}

In general, the Shell connects to the server using TCP connections, unless the
?{not __mariadb_build}
connection data contains the options required to create a Unix-domain socket,
Windows named pipe, or Windows shared memory connection.
?{}
?{__mariadb_build}
connection data contains the options required to create a Unix-domain socket or
Windows named pipe connection.
?{}

Unix-domain Socket Connections

To connect to a local MariaDB server using a Unix-domain socket, the host must
be set to 'localhost', no port number should be provided and the socket path
should be provided.

?{__have_x_protocol}
When using the MySQL protocol, the socket path might not be provided, in such
case a default path for the socket file will be used.
?{}
?{not __have_x_protocol}
With a mariadb:// or mysql:// URI for localhost and no port, the socket path
can be left out; the default socket file is then used.
?{}

When using a connection dictionary, the socket path is set as the value for the
socket option.

When using a URI, the socket path must be URL encoded as follows:

- user@/path%2Fto%2Fsocket.sock
- user@./path%2Fto%2Fsocket.sock
- user@../path%2Fto%2Fsocket.sock

It is possible to skip the URL encoding by enclosing the socket path in
parenthesis:

- user@(/path/to/socket.sock)
- user@(./path/to/socket.sock)
- user@(../path/to/socket.sock)

Windows Named Pipe Connections

To connect to MariaDB server using a named pipe the host must be set to '.', no
port number should be provided.

If the pipe name is not provided the default pipe name will be used: MySQL.

When using a connection dictionary, the named pipe name is set as the value for
the socket option.

When using a URI, if the named pipe has invalid characters for a URL, they must
be URL encoded. URL encoding can be skipped by enclosing the pipe name in
parenthesis:

- user@\\.\named.pipe
- user@(\\.\named.pipe)

?{__have_x_protocol}
Named pipe connections are only supported on the MySQL protocol.

Windows Shared Memory Connections

Shared memory connections are only allowed if the server has shared memory
connections enabled using the default shared memory base name: MySQL.

To connect to a local MariaDB server using shared memory the host should be set
to 'localhost' and no port should be provided.

If the server does not have shared memory connections enabled using the default
base name, the connection will be done using TCP.

Shared memory connections are only supported on the MySQL protocol.
?{}
?{not __have_x_protocol}
Windows Shared Memory Connections

MariaDB Shell doesn't make shared memory connections: a local connection
without a socket or a named pipe uses TCP, even when the server has shared
memory connections enabled.
?{}

#@<OUT> Help on extension objects
The MariaDB Shell allows for an extension of its base functionality by using
special objects called Extension Objects.

Once an extension object has been created it is possible to attach different
type of object members such as:

- Functions
- Properties
- Other extension objects

Once an extension object has been fully defined it can be registered as a
regular Global Object. This way the object and its members will be available in
the scripting languages the MariaDB Shell supports, just as any other global
object such as shell, util, etc.

Extending the MariaDB Shell with extension objects follows this pattern:

- Creation of a new extension object.
- Addition of members (properties, functions)
- Registration of the object

Creation of a new extension object is done through the
shell.create_extension_object function.

Members can be attached to the extension object by calling the
shell.add_extension_object_member function.

Registration of an extension object as a global object can be done by calling
the shell.register_global function.

Alternatively, the extension object can be added as a member of another
extension object by calling the shell.add_extension_object_member function.

You can get more details on these functions by executing:

- \? create_extension_object
- \? add_extension_object_member
- \? register_global

Naming Convention

Give member names in camelCaseNaming, as the 'name' parameter of the
shell.add_extension_object_member function. The MariaDB Shell exposes them in
snake_case_naming in Python mode, as it does for the members of its own
objects.

NOTE: the naming convention is only applicable for extension object members. A
global object is available under exactly the name used to register it.

Example:

# Sample python function to be added to an extension object
def some_python_function():
  print ("Hello world!")

# The extension object is created
obj = shell.create_extension_object()

# The sample function is added as member
# NOTE: The member name using camelCaseNaming
shell.add_extension_object_member(obj, "mySampleFunction",
some_python_function)

# The extension object is registered
shell.register_global("myCustomObject", obj)

Calling in Python:

# Member is available using snake_case_naming
MariaDB localhost:3306 ssl  Py > myCustomObject.my_sample_function()
Hello World!

Automatic Loading of Extension Objects

The MariaDB Shell startup logic scans for extension scripts at the following
paths:

- Windows: %AppData%/MariaDB/mariadb-shell/init.d
- Others ~/.mariadb-shell/init.d

An extension script is a Python (*.py) file which will be automatically
processed when the MariaDB Shell starts.

These scripts can be used to define extension objects so there are available
right away when the MariaDB Shell starts.

#@<OUT> unparse_uri
NAME
      unparse_uri - Formats the given connection options to a URI string
                    suitable for MariaDB Shell.

SYNTAX
      shell.unparse_uri(options)

WHERE
      options: a dictionary with the connection options.

RETURNS
      A URI string

DESCRIPTION
?{__have_x_protocol}
      This function assembles a MySQL connection string which can be used in
      the shell or X DevAPI connectors.
?{}
?{not __have_x_protocol}
      This function assembles a connection string that can be used in the
      shell.
?{}

#@<OUT> dump_rows
NAME
      dump_rows - Formats and dumps the given resultset object to the console.

SYNTAX
      shell.dump_rows(result, format)

WHERE
      result: The resultset object to dump
      format: One of table, tabbed, vertical, json, ndjson, json/raw,
              json/array, json/pretty. Default is table.

RETURNS
      The number of printed rows

DESCRIPTION
      This function shows a resultset object returned by a DB Session query in
      the same formats supported by the shell.

      Note that the resultset will be consumed by the function.

#@<OUT> ShellContextWrapper
NAME
      ShellContextWrapper - Holds shell context which is used by a thread,
                            gives access to the shell context object through
                            get_shell().

DESCRIPTION
      Holds shell context which is used by a thread, gives access to the shell
      context object through get_shell().

PROPERTIES
      globals
            Gives access to the global objects registered on the context.

FUNCTIONS
      finalize()
              Explicitly finalizes the Shell Context object releasing the log
            file handle.

      get_shell()
              Shell object in its own context

      help([member])
            Provides help about this class and its members

#@<OUT> ShellContextWrapper.globals
NAME
      globals - Gives access to the global objects registered on the context.

SYNTAX
      <ShellContextWrapper>.globals

#@<OUT> ShellContextWrapper.get_shell
NAME
      get_shell -   Shell object in its own context

SYNTAX
      <ShellContextWrapper>.get_shell()

RETURNS
      Shell

DESCRIPTION
        This function returns shell object that has its own scope.
