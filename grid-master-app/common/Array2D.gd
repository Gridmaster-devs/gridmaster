class_name Array2D
extends Resource
## Class that represents a 2D array

@export var internal_array : Array[Variant] = [] ## The internal 1D array storing all the elements
@export var width : int ## Width of the array
@export var height : int ## Height of the array


## Returns the item at the specified index
func getItem(x : int, y : int) -> Variant:
	return internal_array[width * y + x]


func get_item_vec(vector : Vector2i) -> Variant:
	return internal_array[width * vector.y + vector.x]


## Sets the item at the specified index to value
func setItem(x : int, y : int, value : Variant) -> void:
	internal_array[width * y + x] = value


## Sets the element at each index based on the fill function
##
## The fill function takes the width and height indices as parameters
func fill(fill_func : Callable):
	for x in width:
		for y in height:
			setItem(x, y, fill_func.call(x, y))


## Calls the to string function on all the elements
func printAll():
	for i in height:
		for j in width:
			var ret_string : String = ""
			ret_string += ("(%s, %s) " % [j, i])
			var obj = getItem(j, i)
			if (obj == null):
				ret_string += ("N/A")
			else:
				ret_string += (obj._to_string())
			
			print(ret_string)
			
			#if (j == width - 1):
				#print("\n")
			#else:
				#print(", ")


func contentToString() -> String:
	var ret_string : String = ""
	for i in height:
		for j in width:
			ret_string += ("(%s, %s) " % [j, i])
			var obj = getItem(j, i)
			if (obj == null):
				ret_string += ("N/A")
			else:
				ret_string += (obj._to_string())
			
			ret_string += "\n"
			
	return ret_string


func init(width_p : int, height_p : int):
	width = width_p
	height = height_p
	
	internal_array.resize(width * height)
