// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'engine.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$EngineError {

 Object get field0;



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is EngineError&&const DeepCollectionEquality().equals(other.field0, field0));
}


@override
int get hashCode => Object.hash(runtimeType,const DeepCollectionEquality().hash(field0));

@override
String toString() {
  return 'EngineError(field0: $field0)';
}


}

/// @nodoc
class $EngineErrorCopyWith<$Res>  {
$EngineErrorCopyWith(EngineError _, $Res Function(EngineError) __);
}


/// Adds pattern-matching-related methods to [EngineError].
extension EngineErrorPatterns on EngineError {
/// A variant of `map` that fallback to returning `orElse`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({TResult Function( EngineError_Command value)?  command,TResult Function( EngineError_Render value)?  render,TResult Function( EngineError_Library value)?  library_,TResult Function( EngineError_NoPhoto value)?  noPhoto,required TResult orElse(),}){
final _that = this;
switch (_that) {
case EngineError_Command() when command != null:
return command(_that);case EngineError_Render() when render != null:
return render(_that);case EngineError_Library() when library_ != null:
return library_(_that);case EngineError_NoPhoto() when noPhoto != null:
return noPhoto(_that);case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// Callbacks receives the raw object, upcasted.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case final Subclass2 value:
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult map<TResult extends Object?>({required TResult Function( EngineError_Command value)  command,required TResult Function( EngineError_Render value)  render,required TResult Function( EngineError_Library value)  library_,required TResult Function( EngineError_NoPhoto value)  noPhoto,}){
final _that = this;
switch (_that) {
case EngineError_Command():
return command(_that);case EngineError_Render():
return render(_that);case EngineError_Library():
return library_(_that);case EngineError_NoPhoto():
return noPhoto(_that);}
}
/// A variant of `map` that fallback to returning `null`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>({TResult? Function( EngineError_Command value)?  command,TResult? Function( EngineError_Render value)?  render,TResult? Function( EngineError_Library value)?  library_,TResult? Function( EngineError_NoPhoto value)?  noPhoto,}){
final _that = this;
switch (_that) {
case EngineError_Command() when command != null:
return command(_that);case EngineError_Render() when render != null:
return render(_that);case EngineError_Library() when library_ != null:
return library_(_that);case EngineError_NoPhoto() when noPhoto != null:
return noPhoto(_that);case _:
  return null;

}
}
/// A variant of `when` that fallback to an `orElse` callback.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({TResult Function( String field0)?  command,TResult Function( String field0)?  render,TResult Function( String field0)?  library_,TResult Function( BigInt field0)?  noPhoto,required TResult orElse(),}) {final _that = this;
switch (_that) {
case EngineError_Command() when command != null:
return command(_that.field0);case EngineError_Render() when render != null:
return render(_that.field0);case EngineError_Library() when library_ != null:
return library_(_that.field0);case EngineError_NoPhoto() when noPhoto != null:
return noPhoto(_that.field0);case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// As opposed to `map`, this offers destructuring.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case Subclass2(:final field2):
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult when<TResult extends Object?>({required TResult Function( String field0)  command,required TResult Function( String field0)  render,required TResult Function( String field0)  library_,required TResult Function( BigInt field0)  noPhoto,}) {final _that = this;
switch (_that) {
case EngineError_Command():
return command(_that.field0);case EngineError_Render():
return render(_that.field0);case EngineError_Library():
return library_(_that.field0);case EngineError_NoPhoto():
return noPhoto(_that.field0);}
}
/// A variant of `when` that fallback to returning `null`
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>({TResult? Function( String field0)?  command,TResult? Function( String field0)?  render,TResult? Function( String field0)?  library_,TResult? Function( BigInt field0)?  noPhoto,}) {final _that = this;
switch (_that) {
case EngineError_Command() when command != null:
return command(_that.field0);case EngineError_Render() when render != null:
return render(_that.field0);case EngineError_Library() when library_ != null:
return library_(_that.field0);case EngineError_NoPhoto() when noPhoto != null:
return noPhoto(_that.field0);case _:
  return null;

}
}

}

/// @nodoc


class EngineError_Command extends EngineError {
  const EngineError_Command(this.field0): super._();
  

@override final  String field0;

/// Create a copy of EngineError
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$EngineError_CommandCopyWith<EngineError_Command> get copyWith => _$EngineError_CommandCopyWithImpl<EngineError_Command>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is EngineError_Command&&(identical(other.field0, field0) || other.field0 == field0));
}


@override
int get hashCode => Object.hash(runtimeType,field0);

@override
String toString() {
  return 'EngineError.command(field0: $field0)';
}


}

/// @nodoc
abstract mixin class $EngineError_CommandCopyWith<$Res> implements $EngineErrorCopyWith<$Res> {
  factory $EngineError_CommandCopyWith(EngineError_Command value, $Res Function(EngineError_Command) _then) = _$EngineError_CommandCopyWithImpl;
@useResult
$Res call({
 String field0
});




}
/// @nodoc
class _$EngineError_CommandCopyWithImpl<$Res>
    implements $EngineError_CommandCopyWith<$Res> {
  _$EngineError_CommandCopyWithImpl(this._self, this._then);

  final EngineError_Command _self;
  final $Res Function(EngineError_Command) _then;

/// Create a copy of EngineError
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? field0 = null,}) {
  return _then(EngineError_Command(
null == field0 ? _self.field0 : field0 // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc


class EngineError_Render extends EngineError {
  const EngineError_Render(this.field0): super._();
  

@override final  String field0;

/// Create a copy of EngineError
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$EngineError_RenderCopyWith<EngineError_Render> get copyWith => _$EngineError_RenderCopyWithImpl<EngineError_Render>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is EngineError_Render&&(identical(other.field0, field0) || other.field0 == field0));
}


@override
int get hashCode => Object.hash(runtimeType,field0);

@override
String toString() {
  return 'EngineError.render(field0: $field0)';
}


}

/// @nodoc
abstract mixin class $EngineError_RenderCopyWith<$Res> implements $EngineErrorCopyWith<$Res> {
  factory $EngineError_RenderCopyWith(EngineError_Render value, $Res Function(EngineError_Render) _then) = _$EngineError_RenderCopyWithImpl;
@useResult
$Res call({
 String field0
});




}
/// @nodoc
class _$EngineError_RenderCopyWithImpl<$Res>
    implements $EngineError_RenderCopyWith<$Res> {
  _$EngineError_RenderCopyWithImpl(this._self, this._then);

  final EngineError_Render _self;
  final $Res Function(EngineError_Render) _then;

/// Create a copy of EngineError
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? field0 = null,}) {
  return _then(EngineError_Render(
null == field0 ? _self.field0 : field0 // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc


class EngineError_Library extends EngineError {
  const EngineError_Library(this.field0): super._();
  

@override final  String field0;

/// Create a copy of EngineError
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$EngineError_LibraryCopyWith<EngineError_Library> get copyWith => _$EngineError_LibraryCopyWithImpl<EngineError_Library>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is EngineError_Library&&(identical(other.field0, field0) || other.field0 == field0));
}


@override
int get hashCode => Object.hash(runtimeType,field0);

@override
String toString() {
  return 'EngineError.library_(field0: $field0)';
}


}

/// @nodoc
abstract mixin class $EngineError_LibraryCopyWith<$Res> implements $EngineErrorCopyWith<$Res> {
  factory $EngineError_LibraryCopyWith(EngineError_Library value, $Res Function(EngineError_Library) _then) = _$EngineError_LibraryCopyWithImpl;
@useResult
$Res call({
 String field0
});




}
/// @nodoc
class _$EngineError_LibraryCopyWithImpl<$Res>
    implements $EngineError_LibraryCopyWith<$Res> {
  _$EngineError_LibraryCopyWithImpl(this._self, this._then);

  final EngineError_Library _self;
  final $Res Function(EngineError_Library) _then;

/// Create a copy of EngineError
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? field0 = null,}) {
  return _then(EngineError_Library(
null == field0 ? _self.field0 : field0 // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc


class EngineError_NoPhoto extends EngineError {
  const EngineError_NoPhoto(this.field0): super._();
  

@override final  BigInt field0;

/// Create a copy of EngineError
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$EngineError_NoPhotoCopyWith<EngineError_NoPhoto> get copyWith => _$EngineError_NoPhotoCopyWithImpl<EngineError_NoPhoto>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is EngineError_NoPhoto&&(identical(other.field0, field0) || other.field0 == field0));
}


@override
int get hashCode => Object.hash(runtimeType,field0);

@override
String toString() {
  return 'EngineError.noPhoto(field0: $field0)';
}


}

/// @nodoc
abstract mixin class $EngineError_NoPhotoCopyWith<$Res> implements $EngineErrorCopyWith<$Res> {
  factory $EngineError_NoPhotoCopyWith(EngineError_NoPhoto value, $Res Function(EngineError_NoPhoto) _then) = _$EngineError_NoPhotoCopyWithImpl;
@useResult
$Res call({
 BigInt field0
});




}
/// @nodoc
class _$EngineError_NoPhotoCopyWithImpl<$Res>
    implements $EngineError_NoPhotoCopyWith<$Res> {
  _$EngineError_NoPhotoCopyWithImpl(this._self, this._then);

  final EngineError_NoPhoto _self;
  final $Res Function(EngineError_NoPhoto) _then;

/// Create a copy of EngineError
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? field0 = null,}) {
  return _then(EngineError_NoPhoto(
null == field0 ? _self.field0 : field0 // ignore: cast_nullable_to_non_nullable
as BigInt,
  ));
}


}

// dart format on
