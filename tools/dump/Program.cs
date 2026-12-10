using System.Reflection;
// Lists the game's classes and members from the BepInEx interop assemblies.
// usage: dump <interop-dir> <assemblyName> --types
//        dump <interop-dir> <assemblyName> <typeRegex> [memberRegex]
var dir = args[0]; var asmName = args[1]; var pat = args[2];
var paths = Directory.GetFiles(dir, "*.dll").Concat(Directory.GetFiles(Path.Combine(dir, "../core"), "*.dll"))
  .Concat(Directory.GetFiles(System.Runtime.InteropServices.RuntimeEnvironment.GetRuntimeDirectory(), "*.dll"))
  .GroupBy(Path.GetFileName).Select(g => g.First());
using var mlc = new MetadataLoadContext(new PathAssemblyResolver(paths));
var asm = mlc.LoadFromAssemblyPath(Path.Combine(dir, asmName + ".dll"));
Type[] types; try { types = asm.GetTypes(); } catch (ReflectionTypeLoadException e) { types = e.Types.Where(t => t != null).ToArray(); }
var flags = BindingFlags.Public|BindingFlags.NonPublic|BindingFlags.Instance|BindingFlags.Static|BindingFlags.DeclaredOnly;
string N(Type t) { try { return t.IsGenericType ? t.Name.Split('`')[0]+"<"+string.Join(",",t.GetGenericArguments().Select(N))+">" : t.Name; } catch { return "?"; } }
if (pat == "--types") { foreach (var t in types) Console.WriteLine(t.FullName); return; }
var rx = new System.Text.RegularExpressions.Regex(pat); var mrx = args.Length > 3 ? new System.Text.RegularExpressions.Regex(args[3]) : null;
string FN(Type t) { try { return t.FullName ?? ""; } catch { return ""; } }
foreach (var t in types.Where(t => rx.IsMatch(FN(t)))) {
  string bt = ""; try { bt = t.BaseType != null ? " : " + N(t.BaseType) : ""; } catch {}
  Console.WriteLine($"== {t.FullName}{bt}");
  try { foreach (var f in t.GetFields(flags)) if (mrx==null||mrx.IsMatch(f.Name)) if (!f.Name.StartsWith("NativeFieldInfoPtr") && !f.Name.StartsWith("NativeMethodInfoPtr")) Console.WriteLine($"  F {(f.IsStatic?"static ":"")}{N(f.FieldType)} {f.Name}"); } catch (Exception e) { Console.WriteLine("  !F " + e.Message); }
  try { foreach (var p in t.GetProperties(flags)) if (mrx==null||mrx.IsMatch(p.Name)) { bool st=false; try { st = (p.GetMethod ?? p.SetMethod)?.IsStatic ?? false; } catch {} Console.WriteLine($"  P {(st?"static ":"")}{N(p.PropertyType)} {p.Name}"); } } catch (Exception e) { Console.WriteLine("  !P " + e.Message); }
  try { foreach (var m in t.GetMethods(flags)) { if (m.IsSpecialName) continue; if (mrx!=null && !mrx.IsMatch(m.Name)) continue; string ps; try { ps = string.Join(", ", m.GetParameters().Select(p => N(p.ParameterType)+" "+p.Name)); } catch { ps="?"; } string r; try { r = N(m.ReturnType);} catch {r="?";} Console.WriteLine($"  M {(m.IsStatic?"static ":"")}{r} {m.Name}({ps})"); } } catch (Exception e) { Console.WriteLine("  !M " + e.Message); }
}
