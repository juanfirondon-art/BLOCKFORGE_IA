import 'project_store.dart';
import 'project_store_factory_io.dart' if (dart.library.js_interop) 'project_store_factory_web.dart' as impl;

ProjectStore createProjectStore() => impl.createProjectStore();
