#@<> Initialization
import os

user_path = testutil.get_user_config_path()
plugins_path = os.path.join(user_path, "plugins")
sample_folder_path = os.path.join(plugins_path, "sample")
sample_path =  os.path.join(sample_folder_path, "init.py")

plugin_code = '''
from mysqlsh.plugin_manager import plugin, plugin_function

@plugin
class decorator:
    """
    Brief description of a decorated plugin.

    This plugin will test that the object and functions can be properly
    registered using python decorators removing the burden of having to call
    the shell APIs for this purpose.

    On this case, a global object will be registered using as name this class
    name.

    Unordered lists are supported using sphinx syntax:

    * Item 1
    * Item 2
    * Item 3
    """

    class inner:
        """
        Brief description of a child plugin object.

        This is a plugin object registered as a child of the decorator plugin,
        it is used to verify that child classes are good to define a composed
        plugin structure.
        """
        pass

    pass

@plugin_function("decorator.testSimpleTypes", cli=True)
def test_simple_types(aString, anInt, aBool, aDict, aList, anUndefined):
    """
    Tests documentation for simple types, no options defined.

    Args:
        aString (str): A string parameter.
        anInt (int): An integer parameter.
        aBool (bool): A boolean parameter.
        aDict (dict): A dictionary parameter.
        aList (list): A list parameter.
        anUndefined: A parameter with no type.

    The simple types function is only used to test how the simple parameters
    are properly documented using the decorator plugins.
    """
    print("aString value:", aString)
    print("anInt value:", anInt)
    print("aBool value:", aBool)
    print("aDict value:", aDict)
    print("aList value:", aList)
    print("anUndefined value:", anUndefined)

@plugin_function("decorator.testOptionalParameters", cli=True)
def test_optional_parameters(aString, anInt, aBool, aDict, aList=[1,2,3], anUndefined=None):
    """
    Tests documentation for optional parameters.

    Args:
        aString (str): A string parameter.
        anInt (int): An integer parameter.
        aBool (bool): A boolean parameter.
        aDict (dict): A dictionary parameter.
        aList (list): A list parameter.
        anUndefined: A parameter with no type.

    The optional parameters function is only used to test how the parameters
    with default values are documented as optional params.
    """
    print("aString value:", aString)
    print("anInt value:", anInt)
    print("aBool value:", aBool)
    print("aDict value:", aDict)
    print("aList value:", aList)
    if anUndefined is not None:
        print("anUndefined value:", anUndefined)

@plugin_function("decorator.testRequiredDictParams", cli=True)
def test_required_dict_params(first, dict_param=dict()):
    """
    Tests documentation for dictionary required parameters.

    Args:
        first (str): First required parameter.
        dict_param (dict): Options.

    Allowed options for dict_param:
        param1 (str,required): First parameter
        param2 (str,required): Second parameter
        description (str): Description

    """
    print("first value:", first)
    print("dict:", dict_param)

@plugin_function("decorator.inner.testOptions", cli=True)
def test_options(stritem, options=None):
    """
    Tests some parameter documentation.

    Args:
        stritem (str): String parameter.
        options (dict): Options to whatever.

    Allowed options for options:
        strOption (str): String parameter.
        intOption (int): String List parameter.
        anyTypeOption: Any type option.

    The options function is only used to test how the options for a
    dictionary are properly documented.

    """
    print("stritem value:", stritem)
    if options is not None:
        print("options:", options)

# This function is to test that option registration is done correctly in the
# following cases:
# - Dict parameter with options, documented as "dict"
# - Dict parameter with options, documented as "dictionary"
# - Dict parameter with no options, documented as "dict"
# - Dict parameter with no options, documented as "dictionary"
#
# In addition does the same testing for nested dictionary options
# - Dict option with options, documented as "dict"
# - Dict option with options, documented as "dictionary"
# - Dict option with no options, documented as "dict"
# - Dict option with no options, documented as "dictionary"
@plugin_function("decorator.inner.testMoreOptions", cli=True)
def test_more_options(dictOne, dictTwo, dictThree, dictFour):
    """
    Tests some parameter documentation.

    Args:
        dictOne (dict): Dictionary with specific options.
        dictTwo (dict): Dictionary with specific options.
        dictThree (dict): Open dictionary.
        dictFour (dict): Open dictionary.

    Allowed options for dictOne:
        optOne (dict): Dictionary option.
        optTwo (dict): Dictionary option.

    Allowed options for dictTwo:
        optThree (dict): Dictionary option.
        optFour (dict): Dictionary option.

    This test ensures the dictionaries and options are properly parsed
    based on the documentation.

    Unordered lists are supported using sphinx syntax:

    * Item 1
    * Item 2
    * Item 3

    Allowed options for optOne:
        strSample (str): sample option

    Allowed options for optThree:
        strLast (str): sample option
    """
    pass

class MyException(Exception):
    pass

def throw_something(text):
    raise MyException(text)

@plugin_function("decorator.inner.testException", cli=True)
def test_exception():
    """
    Test that exception is wrapped correctly.
    """
    throw_something("My Exception Message")
'''

plugin_folder_path = os.path.join(plugins_path, "cli_tester")
plugin_path =  os.path.join(plugin_folder_path, "init.py")
testutil.mkdir(plugin_folder_path, True)
testutil.create_file(plugin_path, plugin_code)

shell_env = ["MARIADB_SHELL_TERM_COLOR_MODE=nocolor", "MARIADB_SHELL_USER_CONFIG_HOME=" + user_path]

def __call_mysqlsh(cmdline_args):
    return testutil.call_mysqlsh(["--quiet-start=2"] + cmdline_args, "", shell_env)

def call_mysqlsh_e(e_arg, py=False):
    return __call_mysqlsh((["--py"] if py else ["--js"]) + ["-ifull", "-e"] + [e_arg])

def call_mysqlsh_py_e(e_arg):
    return call_mysqlsh_e(e_arg, True)

def call_mysqlsh_cli(*cmdline_args):
    return __call_mysqlsh(["--"] + [arg for arg in cmdline_args])


# Using the Plugin In JavaScript
# ==============================
#@<> Lists help of plugin (js) {__have_js}$
rc = call_mysqlsh_e("\\? decorator")

#@<> Lists help of plugin child object (js) {__have_js}$
rc = call_mysqlsh_e("\\? decorator.inner")

#@<> Lists help of plugin function for simple type parameters (js) {__have_js}$
rc = call_mysqlsh_e("\\? decorator.testSimpleTypes")

#@<> Lists help of plugin function with optional parameters (js) {__have_js}$
rc = call_mysqlsh_e("\\? decorator.testOptionalParameters")

#@<> Lists help of plugin function with required dictionary parameters (js) {__have_js}$
rc = call_mysqlsh_e("\\? decorator.testRequiredDictParams")

#@<> Lists help of plugin function with options (js) {__have_js}$
rc = call_mysqlsh_e("\\? decorator.inner.testOptions")

#@<> Test calling simple types function (js) {__have_js}$
rc = call_mysqlsh_e("decorator.testSimpleTypes('one', 2, false, {whateverOption:'whateverValue'}, [1,2,3], 'Some Value')")

#@<> Test calling function with optionals 1 (js) {__have_js}$
rc = call_mysqlsh_e("decorator.testOptionalParameters('two', 1, true, {whateverOption:'whateverValue'})")

#@<> Test calling function with optionals 2 (js) {__have_js}$
rc = call_mysqlsh_e("decorator.testOptionalParameters('two', 1, true, {whateverOption:'whateverValue'}, [4,5,6])")

#@<> Test calling function with optionals 3 (js) {__have_js}$
rc = call_mysqlsh_e("decorator.testOptionalParameters('two', 1, true, {whateverOption:'whateverValue'}, [4,5,6], {anykey:'anyValue'})")

#@<> Test calling function with required dictionary parameters 1 (js) {__have_js}$
rc = call_mysqlsh_e("decorator.testRequiredDictParams('one')")

#@<> Test calling function with required dictionary parameters 2 (js) {__have_js}$
rc = call_mysqlsh_e("decorator.testRequiredDictParams('one', {'param1': 'value1'})")

#@<> Test calling function with required dictionary parameters 3 (js) {__have_js}$
rc = call_mysqlsh_e("decorator.testRequiredDictParams('one', {'param1': 'value1', 'param2': 'value2'})")

#@<> Test calling function with options 1 (js) {__have_js}$
rc = call_mysqlsh_e("decorator.inner.testOptions('Passing No Options')")

#@<> Test calling function with options 2 (js) {__have_js}$
rc = call_mysqlsh_e("decorator.inner.testOptions('Passing Options', {strOption:'String Option Value', intOption: 45, anyTypeOption:[1,'one',true]})")

#@<> Function Call Errors (js) {__have_js}$
rc = call_mysqlsh_e("decorator.testSimpleTypes(1, 2, false, {whateverOption:'whateverValue'}, [1,2,3], 'Some Value')")
rc = call_mysqlsh_e("decorator.testSimpleTypes('one', 'two', false, {whateverOption:'whateverValue'}, [1,2,3], 'Some Value')")
rc = call_mysqlsh_e("decorator.testSimpleTypes('one', 2, 'error', {whateverOption:'whateverValue'}, [1,2,3], 'Some Value')")
rc = call_mysqlsh_e("decorator.testSimpleTypes('one', 2, false, [1,2], [1,2,3], 'Some Value')")
rc = call_mysqlsh_e("decorator.testSimpleTypes('one', 2, false, {whateverOption:'whateverValue'}, 'error', 'Some Value')")
rc = call_mysqlsh_e("decorator.testSimpleTypes('one', 2, false, {whateverOption:'whateverValue'}, [1,2,3])")
rc = call_mysqlsh_e("decorator.inner.testOptions('Passing Options', {invalidOption:'String Option Value'})")

# Using the Plugin In Python
# ==========================
#@<> Lists help of plugin (py)
rc = call_mysqlsh_py_e("\\? decorator")

#@<> Lists help of plugin child object (py)
rc = call_mysqlsh_py_e("\\? decorator.inner")

#@<> Lists help of plugin function for simple type parameters (py)
rc = call_mysqlsh_py_e("\\? decorator.test_simple_types")

#@<> Lists help of plugin function with optional parameters (py)
rc = call_mysqlsh_py_e("\\? decorator.test_optional_parameters")

#@<> Lists help of plugin function with required dictionary parameters (py)
rc = call_mysqlsh_py_e("\\? decorator.test_required_dict_params")

#@<> Lists help of plugin function with options (py)
rc = call_mysqlsh_py_e("\\? decorator.inner.test_options")

#@<> Lists help of function with open and fixed options in params and options (py)
rc = call_mysqlsh_py_e("\\? decorator.inner.test_more_options")

#@<> Test calling simple types function (py)
rc = call_mysqlsh_py_e("decorator.test_simple_types('one', 2, False, {'whateverOption':'whateverValue'}, [1,2,3], 'Some Value')")

#@<> Test calling function with optionals 1 (py)
rc = call_mysqlsh_py_e("decorator.test_optional_parameters('two', 1, True, {'whateverOption':'whateverValue'})")

#@<> Test calling function with optionals 2 (py)
rc = call_mysqlsh_py_e("decorator.test_optional_parameters('two', 1, True, {'whateverOption':'whateverValue'}, [4,5,6])")

#@<> Test calling function with optionals 3 (py)
rc = call_mysqlsh_py_e("decorator.test_optional_parameters('two', 1, True, {'whateverOption':'whateverValue'}, [4,5,6], {'anykey':'anyValue'})")

#@<> Test calling function with required dictionary parameters 1 (py)
rc = call_mysqlsh_py_e("decorator.test_required_dict_params('one')")

#@<> Test calling function with required dictionary parameters 2 (py)
rc = call_mysqlsh_py_e("decorator.test_required_dict_params('one', {'param1': 'value1'})")

#@<> Test calling function with required dictionary parameters 3 (py)
rc = call_mysqlsh_py_e("decorator.test_required_dict_params('one', {'param1': 'value1', 'param2': 'value2'})")

#@<> Test calling function with options 1 (py)
rc = call_mysqlsh_py_e("decorator.inner.test_options('Passing No Options')")

#@<> Test calling function with options 2 (py)
rc = call_mysqlsh_py_e("decorator.inner.test_options('Passing Options', {'strOption':'String Option Value', 'intOption': 45, 'anyTypeOption':[1,'one',True]})")

#@<> Function Call Errors (py)
rc = call_mysqlsh_py_e("decorator.test_simple_types(1, 2, False, {'whateverOption':'whateverValue'}, [1,2,3], 'Some Value')")
rc = call_mysqlsh_py_e("decorator.test_simple_types('one', 'two', False, {'whateverOption':'whateverValue'}, [1,2,3], 'Some Value')")
rc = call_mysqlsh_py_e("decorator.test_simple_types('one', 2, 'error', {'whateverOption':'whateverValue'}, [1,2,3], 'Some Value')")
rc = call_mysqlsh_py_e("decorator.test_simple_types('one', 2, False, 'error', [1,2,3], 'Some Value')")
rc = call_mysqlsh_py_e("decorator.test_simple_types('one', 2, False, {'whateverOption':'whateverValue'}, 'error', 'Some Value')")
rc = call_mysqlsh_py_e("decorator.test_simple_types('one', 2, False, {'whateverOption':'whateverValue'}, [1,2,3])")
rc = call_mysqlsh_py_e("decorator.inner.test_options('Passing Options', {'invalidOption':'String Option Value'})")

#@<> Function call errors should not include traceback (py)
rc = call_mysqlsh_py_e("""try:
    decorator.inner.test_exception()
except Exception as e:
    import traceback
    print(traceback.format_exception_only(type(e), e))

""")
EXPECT_STDOUT_NOT_CONTAINS("Traceback")
EXPECT_STDOUT_CONTAINS("MyException: My Exception Message")

###########################
# Using the Plugin As CLI
# ==========================
#@<> Lists help of plugin (cli)
rc = call_mysqlsh_cli("decorator", "--help")

#@<> Lists help of plugin child object (cli)
rc = call_mysqlsh_cli("decorator", "inner", "--help")

#@<> Lists help of plugin function for simple type parameters (cli)
rc = call_mysqlsh_cli("decorator", "test_simple_types", "--help")

#@<> Lists help of plugin function with options (cli)
rc = call_mysqlsh_cli("decorator", "inner", "test_options", "--help")

#@<> Test calling simple types function (cli)
rc = call_mysqlsh_cli("decorator", "test_simple_types", 'one', "2", "false", '--whateverOption=whateverValue', "1,2,3", "--an-undefined=\'Some Value\'")

#@<> Test calling function with optionals 1 (cli)
rc = call_mysqlsh_cli("decorator", "test_optional_parameters", 'two', "1", "true", '--whateverOption=whateverValue')

#@<> Test calling function with optionals 2 (cli)
rc = call_mysqlsh_cli("decorator", "test_optional_parameters", 'two', "1", "True", "--whateverOption=whateverValue", "4,5,6")

#@<> Test calling function with optionals 3 (cli)
rc = call_mysqlsh_cli("decorator", "test_optional_parameters", 'two', "1", "True", '--whateverOption=whateverValue', "4,5,6", '--anykey=anyValue')

#@<> Test calling function with options 1 (cli)
rc = call_mysqlsh_cli("decorator", "inner", "test_options", 'Passing No Options')


#@<> BUG#33451028 - Unable to register plugin named as pre-exiting plugin nested object
aaa_plugin_code = '''
from mysqlsh.plugin_manager import plugin, plugin_function

@plugin
class aaa:
    """
    Brief description of the aaa plugin.
    """

    class bbb:
        """
        Brief description of aaa.bbb plugin object.
        """
        pass

    pass
'''

bbb_plugin_code = '''
from mysqlsh.plugin_manager import plugin, plugin_function

@plugin
class bbb:
    """
    Brief description of the bbb plugin.
    """

    class aaa:
        """
        Brief description of aaa.bbb plugin object.
        """
        pass

    pass
'''

aaa_folder_path = os.path.join(plugins_path, "aaa")
bbb_folder_path = os.path.join(plugins_path, "bbb")
aaa_path =  os.path.join(aaa_folder_path, "init.py")
bbb_path =  os.path.join(bbb_folder_path, "init.py")
testutil.mkdir(aaa_folder_path, True)
testutil.mkdir(bbb_folder_path, True)
testutil.create_file(aaa_path, aaa_plugin_code)
testutil.create_file(bbb_path, bbb_plugin_code)


#@<OUT> Help for aaa {__have_js}
rc = call_mysqlsh_e("\\? aaa")

#@<OUT> aaa.help() {__have_js}
rc = call_mysqlsh_e("aaa.help()")

#@<OUT> Help for nested aaa {__have_js}
rc = call_mysqlsh_e("\\? bbb.aaa")

#@<OUT> bbb.aaa.help() {__have_js}
rc = call_mysqlsh_e("bbb.aaa.help()")

#@<OUT> Help for bbb {__have_js}
rc = call_mysqlsh_e("\\? bbb")

#@<OUT> bbb.help() {__have_js}
rc = call_mysqlsh_e("bbb.help()")

#@<OUT> Help for nested bbb {__have_js}
rc = call_mysqlsh_e("\\? aaa.bbb")

#@<OUT> aaa.bbb.help() {__have_js}
rc = call_mysqlsh_e("aaa.bbb.help()")

#@<OUT> Help from thread
test_thread_code = """
import threading

def test_help():
    print(aaa.help())

t = threading.Thread(target=test_help)
t.start()
t.join()
"""

testutil.create_file("thread_test.py", test_thread_code)
rc = __call_mysqlsh(["--py", "-f", "thread_test.py"])
testutil.rmfile("thread_test.py")

#@<> Bug#33462107 - plugin_function: unable to attach function to existing object {__have_js}
sample_plugin_code = '''
from mysqlsh.plugin_manager import plugin, plugin_function

@plugin
class sample():
    """
    A sample plugin
    """

    class myObject():
        """
        A nested object...
        """

@plugin_function("sample.myObject.testFunction")
def test():
    print("My test function")
'''

testutil.mkdir(sample_folder_path, True)
testutil.create_file(sample_path, sample_plugin_code)

WIPE_OUTPUT()
call_mysqlsh_e("sample.myObject.testFunction()")
EXPECT_STDOUT_CONTAINS("My test function")

WIPE_OUTPUT()
call_mysqlsh_py_e("sample.my_object.test_function()")
EXPECT_STDOUT_CONTAINS("My test function")

#@<> Plugin shell incompatible, shell version out of valid range
version = shell.version.split()[1].split('-')[0].split('.')
base_version = f"{version[0]}.{version[1]}."
v_plus_1 = base_version + str(int(version[2])+1)
v_minus_1 = base_version + str(int(version[2])-1)
v_minus_2 = base_version + str(int(version[2])-2)
base_version = base_version + version[2]

plugin_code = f'''
from mysqlsh.plugin_manager import plugin, plugin_function

@plugin(shell_version_min="{v_minus_2}", shell_version_max="{v_minus_1}")
class sample():
    """
    A sample plugin
    """

@plugin_function("sample.testFunction")
def test():
    print("My test function")
'''
testutil.create_file(sample_path, plugin_code)

testutil.call_mysqlsh(["-e", "shell.version"], "", shell_env)

EXPECT_STDOUT_CONTAINS("Could not register plugin object 'sample'.")
EXPECT_STDOUT_CONTAINS(f"This plugin requires Shell between versions {v_minus_2} and {v_minus_1}.")


#@<> Plugin shell incompatible, shell version above max version
plugin_code = f'''
from mysqlsh.plugin_manager import plugin, plugin_function

@plugin(shell_version_max="{v_minus_1}")
class sample():
    """
    A sample plugin
    """

@plugin_function("sample.testFunction")
def test():
    print("My test function")
'''
testutil.rmfile(sample_path)
testutil.create_file(sample_path, plugin_code)

testutil.call_mysqlsh(["-e", "shell.version"], "", shell_env)

EXPECT_STDOUT_CONTAINS("Could not register plugin object 'sample'.")
EXPECT_STDOUT_CONTAINS(f"This plugin does not work on Shell versions newer than {v_minus_1}.")


#@<> Plugin shell incompatible, shell version below min version
plugin_code = f'''
from mysqlsh.plugin_manager import plugin, plugin_function

@plugin(shell_version_min="{v_plus_1}")
class sample():
    """
    A sample plugin
    """

@plugin_function("sample.testFunction")
def test():
    print("My test function")
'''
testutil.rmfile(sample_path)
testutil.create_file(sample_path, plugin_code)

testutil.call_mysqlsh(["-e", "shell.version"], "", shell_env)

EXPECT_STDOUT_CONTAINS("Could not register plugin object 'sample'.")
EXPECT_STDOUT_CONTAINS(f"This plugin requires at least Shell version {v_plus_1}.")


#@<> Extending utils object
plugin_code = f'''
from mysqlsh.plugin_manager import plugin, plugin_function

@plugin(parent="util")
class sample():
    """
    A sample plugin
    """

@plugin_function("util.utilTest", cli=True)
def util_test():
    print("My custom function at util.")

@plugin_function("util.sample.testFunction", cli=True)
def test():
    print("My inner function at util.sample.")
'''
testutil.rmfile(sample_path)
testutil.create_file(sample_path, plugin_code)

testutil.call_mysqlsh(["--", "util", "util-test"], "", shell_env)
testutil.call_mysqlsh(["--", "util", "sample", "test-function"], "", shell_env)

EXPECT_STDOUT_CONTAINS("My custom function at util.")
EXPECT_STDOUT_CONTAINS(f"My inner function at util.sample.")


#@<> Plugin call with python object as parameter
plugin_code = f'''
from mysqlsh.plugin_manager import plugin, plugin_function

@plugin
class sample():
    """
    A sample plugin
    """

@plugin_function("sample.test")
def test(session, sql):
    session.run_sql(sql)
'''

script_code = f'''
class DrySession():
    def run_sql(self, sql):
        print(f"EXECUTED SQL: {{sql}}")

session = DrySession()

sample.test(session, "SELECT * FROM SAKILA.ACTOR")
'''


testutil.rmfile(sample_path)
testutil.create_file(sample_path, plugin_code)
testutil.create_file("my-script.py", script_code)

testutil.call_mysqlsh(["--py", "-f", "my-script.py"], "", shell_env)

EXPECT_STDOUT_CONTAINS("EXECUTED SQL: SELECT * FROM SAKILA.ACTOR")


#@<> Help on different plugins with different implementations for same object.function
plugin_code = f'''
from mysqlsh.plugin_manager import plugin, plugin_function


@plugin
class plugin1():
    """Plugin to manage the MySQL REST Data Service (MRS)."""

    class list():
        """Used to list MRS objects."""


@plugin
class plugin2():
    """Plugin to manage the MySQL Database Service on OCI."""

    class list():
        """Used to list OCI objects."""


@plugin_function('plugin1.list.data', shell=True, cli=True, web=True)
def listdata1(one, two, three):
    """Get users configured within a service and/or auth_app

    Args:
        one (str): Use this service_id to search for all users within this service.
        two (str): Use this auth_app_id to list all the users for this auth_app.
        three (object): The database session to use.

    Returns:
        None
    """
    pass


@plugin_function('plugin2.list.data')
def listdata2(four, five, six):
    """Lists users

    Lists all users of a given compartment.

    Args:
        four (object): An OCI config object or None.
        five (bool): If set to false exceptions are raised
        six (bool): If set to true, a list object is returned.

    Returns:
        A list of users
    """
    pass

@plugin_function('plugin2.list.webData', shell=False, cli=False, web=True)
def listdata3(four, five, six):
    """Lists users

    Lists all users of a given compartment.

    Args:
        four (object): An OCI config object or None.
        five (bool): If set to false exceptions are raised
        six (bool): If set to true, a list object is returned.

    Returns:
        A list of users
    """
    pass
'''


testutil.rmfile(sample_path)
testutil.create_file(sample_path, plugin_code)

#@ plugin1.list.data
rc = call_mysqlsh_py_e("\\? plugin1.list.data")

#@ plugin2.list.data
rc = call_mysqlsh_py_e("\\? plugin2.list.data")

#@<> plugin2.list.webData
rc = call_mysqlsh_py_e("\\? plugin2.list.webData")
EXPECT_STDOUT_CONTAINS("No help items found matching 'plugin2.list.webData'")


#@<> Ensure web only plugin is available
web_plugins_code = """
from mysqlsh.plugin_manager import registrar

for definition in registrar.get_registry():
    if definition.web and not definition.shell:
        print(f"Found web only plugin: {definition.fully_qualified_name}")
"""

testutil.create_file("web_plugins.py", web_plugins_code)
testutil.call_mysqlsh(["--quiet-start=2", "--py", "-f", "web_plugins.py"])
EXPECT_STDOUT_CONTAINS("Found web only plugin: plugin2.list.webData")


#@<> MCP tool definitions are in the registry as given
plugin_code = '''
from mysqlsh.plugin_manager import plugin, plugin_function

@plugin
class sample():
    """
    A sample plugin
    """

@plugin_function("sample.listOrders", mcp={"group": "orders", "readOnly": True, "paths": ["target"]})
def list_orders(target, session=None):
    """Lists orders.

    Args:
        target (str): Where to write them.
        session (object): The session to use.
    """
    pass

@plugin_function("sample.checksumAll", shell=False, mcp={"group": "orders", "name": "checksum", "task": True})
def checksum_all(session=None, task=None):
    """Checksums the orders.

    Args:
        session (object): The session to use.
        task (object): The background task.
    """
    pass

@plugin_function("sample.notATool")
def not_a_tool():
    """Not offered to MCP."""
    pass
'''
testutil.rmfile(sample_path)
testutil.create_file(sample_path, plugin_code)

mcp_plugins_code = """
from mysqlsh.plugin_manager import registrar

for definition in registrar.get_registry():
    if definition.fully_qualified_name.startswith("sample."):
        print(f"MCP {definition.fully_qualified_name}: {definition.mcp}")
print(f"In the shell: {sorted(name for name in dir(sample) if not name.startswith('_'))}")
"""

testutil.create_file("mcp_plugins.py", mcp_plugins_code)
__call_mysqlsh(["--py", "-f", "mcp_plugins.py"])
# stored as given: the registry's reader checks them and fills in defaults
EXPECT_STDOUT_CONTAINS("MCP sample.listOrders: {'group': 'orders', 'readOnly': True, 'paths': ['target']}")
EXPECT_STDOUT_CONTAINS("MCP sample.checksumAll: {'group': 'orders', 'name': 'checksum', 'task': True}")
EXPECT_STDOUT_CONTAINS("MCP sample.notATool: None")
# the MCP-only function is not in the shell
EXPECT_STDOUT_CONTAINS("In the shell: ['help', 'list_orders', 'not_a_tool']")

#@<> An MCP tool definition must be a dictionary
plugin_code = '''
from mysqlsh.plugin_manager import plugin, plugin_function

@plugin
class sample():
    """
    A sample plugin
    """

@plugin_function("sample.listOrders", mcp=True)
def list_orders(target):
    """Lists orders.

    Args:
        target (str): Where to write them.
    """
    pass
'''

testutil.rmfile(sample_path)
testutil.create_file(sample_path, plugin_code)
WIPE_OUTPUT()
# Not __call_mysqlsh: --quiet-start=2 hides what plugins print while loading
testutil.call_mysqlsh(["--py", "-e", "print('loaded')"], "", shell_env)
EXPECT_STDOUT_CONTAINS("Could not register function 'listOrders' as a member of the sample plugin object.\nERROR: The mcp argument must be a dictionary, e.g. mcp={'group': 'orders'}.")


#@<> A function the shell refused is not in the registry
plugin_code = '''
from mysqlsh.plugin_manager import plugin, plugin_function

@plugin
class sample():
    """
    A sample plugin
    """

@plugin_function("sample.listOrders", mcp={"group": "orders"})
def first():
    """The first."""
    pass

try:
    @plugin_function("sample.listOrders", mcp={"group": "orders", "name": "second"})
    def second():
        """The second, of a name the object has."""
        pass
except Exception:
    pass
'''

testutil.rmfile(sample_path)
testutil.create_file(sample_path, plugin_code)
WIPE_OUTPUT()
# Not __call_mysqlsh: --quiet-start=2 hides what plugins print while loading
testutil.call_mysqlsh(["--py", "-f", "mcp_plugins.py"], "", shell_env)
EXPECT_STDOUT_CONTAINS("The object already has a 'listOrders' member.")
EXPECT_STDOUT_CONTAINS("MCP sample.listOrders: {'group': 'orders'}")
EXPECT_STDOUT_NOT_CONTAINS("'name': 'second'")


#@<> MSM extension definitions are in the registry as given
plugin_code = '''
from mysqlsh.plugin_manager import plugin, plugin_function

@plugin
class sample():
    """
    A sample plugin
    """

@plugin_function("sample.auditTables", msm={"caption": "Audit tables", "objects": {"kinds": ["tables"]}})
def audit_tables(schema_project_path, objects=None):
    """Audits tables.

    Args:
        schema_project_path (str): The schema project.
        objects (dict): The tables selected.
    """
    pass

@plugin_function("sample.notAnExtension")
def not_an_extension():
    """No MSM extension."""
    pass

try:
    @plugin_function("sample.wrong", msm=True)
    def wrong():
        """Its definition is no dictionary."""
        pass
except Exception:
    pass
'''
testutil.rmfile(sample_path)
testutil.create_file(sample_path, plugin_code)

msm_plugins_code = """
from mysqlsh.plugin_manager import registrar

for definition in registrar.get_registry():
    if definition.fully_qualified_name.startswith("sample."):
        print(f"MSM {definition.fully_qualified_name}: {definition.msm}")
"""

testutil.create_file("msm_plugins.py", msm_plugins_code)
WIPE_OUTPUT()
# Not __call_mysqlsh: --quiet-start=2 hides what plugins print while loading
testutil.call_mysqlsh(["--py", "-f", "msm_plugins.py"], "", shell_env)
EXPECT_STDOUT_CONTAINS("MSM sample.auditTables: {'caption': 'Audit tables', 'objects': {'kinds': ['tables']}}")
EXPECT_STDOUT_CONTAINS("MSM sample.notAnExtension: None")
EXPECT_STDOUT_CONTAINS("Could not register function 'wrong' as a member of the sample plugin object.\nERROR: The msm argument must be a dictionary, e.g. msm={'caption': 'Generate audit log triggers'}.")
EXPECT_STDOUT_NOT_CONTAINS("MSM sample.wrong")


#@<> Finalization
testutil.rmdir(plugins_path, True)
testutil.rmfile("my-script.py")
testutil.rmfile("web_plugins.py")
testutil.rmfile("mcp_plugins.py")
testutil.rmfile("msm_plugins.py")
