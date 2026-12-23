class_name FileTransferManager
extends Node
## Class that handles file downloads and uploads, on the web and locally
##
## For downloading, you can just call the download_data function.
## For uploading, you have to first connect to the corresponding signals, and only
## then call upload_data.
## The "res.tres" files are because Godot's resource handlers cannot handle data directly,
## and must have access to a file on the filesystem.

# TODO: This currently only handles .tres files, not .res files
# TODO: There is some jank with the windows on the web upload
# TODO: This should clean up the "res.tres" files after they're used

# NOTE: The temp files shouldn't start colliding because you'd need 2 perfectly timed
# downloads at the same time, but it's not impossible

signal file_uploaded(file_data : PackedByteArray) ## Emitted when a non-resource is uploaded by the user
signal resource_uploaded(resource : Resource) ## Emitted when a resource is uploaded by the user
signal file_upload_cancelled() ## Emitted when a file-upload is cancelled
## Emitted when a selected resource file cannot be loaded.
signal resource_load_failed(reason: String)

var process_ongoing : bool = false ## Whether we have a file dialog open right now
var current_dialog : FileDialog ## Reference to the current file dialog if there is one so it can be freed
var current_data : Variant ## Reference to the current resource that is being downloaded
var is_type_resource : bool ## Whether the uploaded / downloaded data is a resource

var current_faw : FileAccessWeb ## Reference to the current file access web object for uploading


## Prompts the user for a download of a file with a specific content and filename.
func download_data(input_data : Variant, default_filename : String, filetypes : String, resource : bool) -> void:
	# If build is running in the browser
	if (OS.has_feature("web") == true):
		var data : PackedByteArray
		if (resource == true):
			var dir := DirAccess.create_temp("temp", false)
			var path : String = dir.get_current_dir() + default_filename

			ResourceSaver.save(input_data, path)
			data = FileAccess.get_file_as_bytes(path)
		else:
			data = var_to_bytes_with_objects(input_data)
		
		JavaScriptBridge.download_buffer(data, default_filename)

	# If build is not running in the browser
	else:
		# If we already have a file dialog window open, we shouldn't open another one
		if (process_ongoing == true): return
		
		process_ongoing = true
		if (resource == true): is_type_resource = true
		var dialog := FileDialog.new()
		
		dialog.access = FileDialog.ACCESS_FILESYSTEM # User can save to anywhere in the filesystem
		dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE # User is prompted to save a file
		dialog.display_mode = FileDialog.DISPLAY_LIST # Files will be shown as a list and not as thumbnails
		dialog.add_filter(filetypes) # Filter how the file can be saved
		dialog.current_file = default_filename
		
		dialog.file_selected.connect(_finish_local_download) # If the user selects a file
		dialog.close_requested.connect(_process_done) # If the user closes the dialog window
		dialog.get_cancel_button().pressed.connect(_process_done) # If the user presses "cancel"
		current_dialog = dialog
		current_data = input_data
		self.add_child(dialog) # I don't know if this is even necessary to show the dialog box to the user?
		dialog.show()


## Gives the user an upload window to upload a file.
##
## Connect to the appropriate upload signal before calling.
func upload_data(filetypes: String, resource: bool) -> void:

	# if we have another upload / download already going
	if (process_ongoing == true): return
	process_ongoing = true
	
	if (resource == true): is_type_resource = true # This is used to determine which signal to emit
	
	# If build is running in the browser
	if (OS.has_feature("web")):
		var file_access_web = FileAccessWeb.new() # New FAW object
		current_faw = file_access_web # Saving it because we can't free it until the upload is done
		
		# Connecting signals
		current_faw.loaded.connect(_finish_web_upload)
		current_faw.upload_cancelled.connect(_web_upload_cancelled)
		current_faw.error.connect(_web_upload_cancelled)
		
		# Opening the pop-up window
		# Annoyingly, FAW takes the filetype parameter in a different way than the dialog window
		# It wants ".jpg, .png" and not "*.jpg, *.png", hence the replace call
		current_faw.open(filetypes.replace("*", ""))


	# If build is not running in the browser
	else:
		var dialog := FileDialog.new()
		
		dialog.access = FileDialog.ACCESS_FILESYSTEM # User can upload from anywhere in the filesystem
		dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE # User is prompted to open a file
		dialog.display_mode = FileDialog.DISPLAY_LIST # Files will be shown as a list and not as thumbnails
		dialog.add_filter(filetypes) # Filter which filetypes can be uploaded
		
		# FileDialog emits file_selected before hiding. Upload handlers may open another exclusive window.
		dialog.file_selected.connect(_finish_local_upload, CONNECT_DEFERRED)
		dialog.close_requested.connect(_local_upload_cancelled) # If the user closes the dialog window
		dialog.get_cancel_button().pressed.connect(_local_upload_cancelled) # If the user presses "cancel"
		current_dialog = dialog
		self.add_child(dialog) # I don't know if this is even necessary to show the dialog box to the user?
		current_dialog.show()


## Finishes the local download.
##
## Called by the dialog window when a filepath is selected.
func _finish_local_download(path : String) -> void:
	if (is_type_resource == true):
		ResourceSaver.save(current_data, path)
	else:
		var file = FileAccess.open(path, FileAccess.WRITE)
		file.store_buffer(var_to_bytes_with_objects(current_data))

	_process_done()

## Finishes a web upload.
##
## Called by the File Access Web object if a file is successfully uploaded.
func _finish_web_upload(_file_name: String, _file_type: String, file_data: String) -> void:
	if (is_type_resource == true):
		_load_uploaded_resource(Marshalls.base64_to_raw(file_data))
	else:
		file_uploaded.emit(var_to_bytes(file_data))
	
	_process_done()


## Called when a web upload is cancelled.
##
## Called by the File Access Web object if a file fails to upload or if the user cancels.
func _web_upload_cancelled() -> void:
	file_upload_cancelled.emit()
	
	_process_done()


## Finishes a local upload.
##
## Called by the dialog window if the user selects a file.
func _finish_local_upload(path: String) -> void:
	if (is_type_resource == true):
		_load_uploaded_resource(FileAccess.get_file_as_bytes(path))

	else:
		var data = FileAccess.get_file_as_bytes(path)
		if (data == null):
			file_upload_cancelled.emit()
		else:
			file_uploaded.emit(data)
	
	_process_done()


func _load_uploaded_resource(file_data: PackedByteArray) -> void:
	var resource: Resource = load_checked_tres(file_data, func(reason: String) -> void:
		resource_load_failed.emit(reason)
	)
	if resource != null:
		resource_uploaded.emit(resource)


## Called when a local upload is cancelled.
##
## Called by the dialog box if the user closes it or presses cancel.
func _local_upload_cancelled() -> void:
	file_upload_cancelled.emit()
	
	_process_done()
	

## Loads a .tres file that a user picked. Returns null, after telling the
## user why, when the file isn't one of the project's own data files.
##
## Never call ResourceLoader.load() directly on a file the user chose: a
## resource file can carry script code that Godot runs while loading it.
## TresValidator rejects such files and returns a cleaned copy of the text.
static func load_checked_tres(file_data: PackedByteArray, report_error: Callable = Callable()) -> Resource:
	var checked := TresValidator.sanitize_bytes(file_data)
	if not checked["valid"]:
		GML.log("Refused to open a file: %s" % checked["reason"], GML.LogLevel.ERROR)
		_report_resource_error(checked["reason"], report_error)
		return null
	var directory := DirAccess.create_temp("gridmaster_checked_upload", false)
	if directory == null:
		_report_resource_error("A temporary directory could not be created.", report_error)
		return null
	var checked_path := directory.get_current_dir().path_join("checked_upload.tres")
	var file := FileAccess.open(checked_path, FileAccess.WRITE)
	if file == null:
		GML.log("Couldn't write %s (error %s)." % [checked_path, FileAccess.get_open_error()], GML.LogLevel.ERROR)
		_report_resource_error("The temporary file could not be written.", report_error)
		return null
	file.store_string(checked["text"])
	file.close()
	var resource := ResourceLoader.load(checked_path, "", ResourceLoader.CACHE_MODE_IGNORE)
	if resource == null:
		_report_resource_error("Godot could not read the resource data.", report_error)
	return resource


static func _report_resource_error(reason: String, report_error: Callable) -> void:
	if report_error.is_valid():
		report_error.call(reason)
	else:
		OS.alert("This file can't be opened.\n\n%s" % reason, "Unsupported file")


## Frees resources and sets the FTM object to a neutral state.
##
## Called by various functions at the end of a process.
func _process_done() -> void:
	process_ongoing = false
	if (current_dialog != null):
		current_dialog.queue_free()
	current_dialog = null
	current_faw = null
	current_data = null
	is_type_resource = false


func _init() -> void:
	pass
