#@<OUT> mysql
NAME
      mysql - Encloses the functions and classes available to interact with a
              MariaDB server.

DESCRIPTION
?{__have_x_protocol}
      Use this module to create a session using the traditional MySQL Protocol,
      for example for MySQL Servers where the X Protocol is not available.

      Note that the API interface on this module is very limited, even you can
      load schemas, tables and views as objects there are no operations
      available on them.

      The purpose of this module is to allow SQL Execution on MySQL Servers
      where the X Protocol is not enabled.
?{}
?{not __have_x_protocol}
      Use this module to open sessions to a MariaDB server and run SQL on them.

      A session runs SQL statements and returns their results; there are no
      schema or table objects.

      Its other functions parse, tokenize and split SQL text, and quote
      identifiers and string literals, without a session.
?{}

      To use the properties and functions available on this module you first
      need to import it.

      When running the shell in interactive mode, this module is automatically
      imported.

CONSTANTS
 - ErrorCode MariaDB server error codes.

FUNCTIONS
      get_classic_session(connectionData[, password])
            Opens a session to a MariaDB server.

      get_session(connectionData[, password])
            Opens a session to a MariaDB server.

      help([member])
            Provides help about this module and its members

      make_account(user, host)
            Joins user and host into an quoted account string.

      parse_data_type(typeDefinition)
            Parse a MySQL data type definition.

      parse_ddl_script(script[, options])
            Parse DDL statements and return the detected object changes.

      parse_statement_ast(statements[, options])
            Parse MySQL statements and return its AST representation.

      quote_identifier(s)
            Quote a string as an SQL identifier, escaping characters when
            needed.

      quote_string(s)
            Quote a string as an SQL string literal, escaping characters when
            needed.

      split_account(account)
            Splits account string into user and host.

      split_script(script[, options])
            Split a SQL script into individual statements.

      tokenize_statement(statement[, options])
            Lexes a MySQL statement into a list of tokens.

      unquote_identifier(s)
            Unquote an SQL identifier.

      unquote_string(s)
            Unquote an SQL string literal.

CLASSES
 - ClassicResult  Allows browsing through the result information after
                  performing an operation on the database.
 - ClassicSession Enables interaction with a MariaDB server.
?{not __have_x_protocol}
 - Column         Represents the metadata for a column in a result.
 - Row            Represents a Row in a Result.
?{}
 - ShellResult    Encapsulates custom query result and metadata.

#@<OUT> mysql.get_classic_session
NAME
      get_classic_session - Opens a session to a MariaDB server.

SYNTAX
      mysql.get_classic_session(connectionData[, password])

WHERE
      connectionData: The connection data for the session
      password: Password for the session

RETURNS
      A ClassicSession

DESCRIPTION
      A ClassicSession object runs operations on the connected MariaDB server.

      Connection Data

      The connection data may be specified in the following formats:

      - A URI string
      - A dictionary with the connection options

      A basic URI string has the following format:

      [scheme://][user[:password]@]<host[:port]|socket>[/schema][?option=value&option=value...]

      For additional information on connection data use \? connection.

#@<OUT> mysql.get_session
NAME
      get_session - Opens a session to a MariaDB server.

SYNTAX
      mysql.get_session(connectionData[, password])

WHERE
      connectionData: The connection data for the session
      password: Password for the session

RETURNS
      A ClassicSession

DESCRIPTION
      A ClassicSession object runs operations on the connected MariaDB server.

      Connection Data

      The connection data may be specified in the following formats:

      - A URI string
      - A dictionary with the connection options

      A basic URI string has the following format:

      [scheme://][user[:password]@]<host[:port]|socket>[/schema][?option=value&option=value...]

      For additional information on connection data use \? connection.

#@<OUT> mysql.help
NAME
      help - Provides help about this module and its members

SYNTAX
      mysql.help([member])

WHERE
      member: If specified, provides detailed information on the given member.
