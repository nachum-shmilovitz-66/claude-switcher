using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Runtime.Serialization;
using System.Runtime.Serialization.Json;
using System.Text;

namespace ClaudeSwitcher.Core
{
    /// <summary>One Claude account: a name the user chose, and the data folder that holds its login.</summary>
    [DataContract]
    public sealed class Account
    {
        public const string MainId = "main";

        [DataMember(Name = "id")] public string Id { get; private set; }
        [DataMember(Name = "name")] public string Name { get; private set; }

        /// <summary>The account Claude uses when it is opened normally. It is never removed.</summary>
        public bool IsMain => Id == MainId;

        public Account(string id, string name) { Id = id; Name = name; }
    }

    public sealed class AccountException : Exception
    {
        public AccountException(string message) : base(message) { }
    }

    /// <summary>
    /// The list of accounts, in &lt;appData&gt;\ClaudeSwitcher\accounts.json, and one data folder per added account,
    /// &lt;appData&gt;\ClaudeSwitcher-&lt;id&gt;. The folders sit directly in AppData\Roaming because Claude's Cowork
    /// service looks for its files at %APPDATA%\&lt;folder name&gt;.
    /// </summary>
    public sealed class AccountStore
    {
        public const string FolderPrefix = "ClaudeSwitcher-";
        private readonly string appData;
        private readonly string? packagedAppData;
        private List<Account> accounts = new List<Account>();

        public IReadOnlyList<Account> Accounts => accounts;

        /// <summary>What the menu shows: nothing while Main is alone, because there is nothing to switch to yet.</summary>
        public IReadOnlyList<Account> Listed => accounts.Count > 1 ? accounts : new List<Account>();
        private string Root => Path.Combine(appData, "ClaudeSwitcher");
        private string ListFile => Path.Combine(Root, "accounts.json");

        /// <param name="appData">%APPDATA%.</param>
        /// <param name="packagedAppData">Where Windows keeps what a packaged Claude writes below %APPDATA%: a login can
        /// be there and not in the account's own folder.</param>
        public AccountStore(string appData, string? packagedAppData = null)
        {
            this.packagedAppData = packagedAppData;
            this.appData = Path.GetFullPath(appData);
            Directory.CreateDirectory(Root);
            Load();
        }

        /// <summary>The account's data folder, or null for the main account (Claude's own folder).</summary>
        public string? FolderOf(Account account) =>
            account.IsMain ? null : Path.Combine(appData, FolderPrefix + account.Id);

        /// <summary>Every existing folder that can hold the account's login.</summary>
        public IReadOnlyList<string> ExistingFolders(Account account) =>
            account.IsMain ? new List<string>() : ExistingFolders(account.Id);

        private List<string> ExistingFolders(string id) =>
            Places.Select(p => Path.Combine(p, FolderPrefix + id)).Where(Directory.Exists).ToList();

        private IEnumerable<string> Places => new[] { appData, packagedAppData }.Where(p => p != null).Select(p => p!);

        public Account? Find(string id) => accounts.FirstOrDefault(a => a.Id == id);

        /// <summary>The account whose data folder a running Claude uses; null folder means started normally.</summary>
        public Account? FindByFolder(string? folder)
        {
            if (folder == null) return Find(Account.MainId);
            string wanted;
            try { wanted = Canonical(folder); }
            catch (Exception e) when (e is ArgumentException || e is NotSupportedException || e is PathTooLongException) { return null; }
            return accounts.FirstOrDefault(a => !a.IsMain
                && string.Equals(Canonical(FolderOf(a)!), wanted, StringComparison.OrdinalIgnoreCase));
        }

        public Account Add(string name)
        {
            name = Checked(name, null);
            var account = new Account(FreeId(name), name);
            Directory.CreateDirectory(FolderOf(account)!);
            Save(accounts.Concat(new[] { account }));
            return account;
        }

        public void Rename(string id, string name)
        {
            if (Find(id) == null) throw new AccountException("That account no longer exists.");
            name = Checked(name, id);
            Save(accounts.Select(a => a.Id == id ? new Account(id, name) : a));
        }

        /// <summary>Takes the account off the list after <paramref name="discard"/> has moved its folders away.
        /// If that fails, the account stays.</summary>
        public void Remove(string id, Action<string> discard)
        {
            var account = Find(id) ?? throw new AccountException("That account no longer exists.");
            if (account.IsMain) throw new AccountException("The main account uses Claude's own data folder and can't be removed here.");
            foreach (var folder in ExistingFolders(account)) discard(folder);
            Save(accounts.Where(a => a.Id != id));
        }

        private string Checked(string name, string? exceptId)
        {
            name = new string(name.Where(c => !char.IsControl(c)).ToArray()).Trim();
            if (name.Length == 0) throw new AccountException("Type a name for the account.");
            if (name.Length > 40) name = name.Substring(0, 40).Trim();
            if (accounts.Any(a => a.Id != exceptId && string.Equals(a.Name, name, StringComparison.CurrentCultureIgnoreCase)))
                throw new AccountException($"There is already an account called \"{name}\".");
            return name;
        }

        private string FreeId(string name)
        {
            var root = Slug(name);
            var id = root;
            for (var n = 2; id == Account.MainId || Find(id) != null || ExistingFolders(id).Count > 0; n++)
                id = root + "-" + n.ToString(CultureInfo.InvariantCulture);
            return id;
        }

        internal static string Slug(string name)
        {
            var slug = new StringBuilder();
            foreach (var c in name.Normalize(NormalizationForm.FormD).ToLowerInvariant())
            {
                if (CharUnicodeInfo.GetUnicodeCategory(c) == UnicodeCategory.NonSpacingMark) continue;
                if ((c >= 'a' && c <= 'z') || (c >= '0' && c <= '9')) slug.Append(c);
                else if (slug.Length > 0 && slug[slug.Length - 1] != '-') slug.Append('-');
            }
            var text = slug.ToString();
            text = (text.Length > 20 ? text.Substring(0, 20) : text).Trim('-');
            return text.Length == 0 ? "account" : text;
        }

        public static bool IsValidId(string? id) =>
            !string.IsNullOrEmpty(id) && id!.Length <= 40 && id[0] != '-'
            && id.All(c => (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '-');

        private static string Canonical(string path) => Path.GetFullPath(path).TrimEnd('\\', '/');

        private void Load()
        {
            var list = new List<Account>();
            if (File.Exists(ListFile))
            {
                try
                {
                    using (var stream = File.OpenRead(ListFile))
                        list = (List<Account>?)Serializer().ReadObject(stream) ?? list;
                }
                catch (Exception e) when (e is SerializationException || e is System.Xml.XmlException || e is FormatException)
                {
                    // Keep the damaged file; the list is rebuilt from the folders below.
                    File.Move(ListFile, Path.Combine(Root, "accounts-damaged-" + Guid.NewGuid().ToString("N").Substring(0, 8) + ".json"));
                }
            }
            // An id becomes a path, so an edited file must not be able to point anywhere else.
            var seen = new HashSet<string>();
            accounts = list.Where(a => a != null && IsValidId(a.Id) && !string.IsNullOrWhiteSpace(a.Name) && seen.Add(a.Id)).ToList();
            if (seen.Add(Account.MainId)) accounts.Insert(0, new Account(Account.MainId, "Main"));

            // A folder that is not on the list still holds a login: show it instead of losing it.
            foreach (var folder in Places.Where(Directory.Exists).SelectMany(p => Directory.GetDirectories(p, FolderPrefix + "*"))
                         .OrderBy(f => f, StringComparer.Ordinal))
            {
                var id = Path.GetFileName(folder).Substring(FolderPrefix.Length);
                if (IsValidId(id) && seen.Add(id)) accounts.Add(new Account(id, id));
            }
        }

        private void Save(IEnumerable<Account> changed)
        {
            var list = changed.ToList();
            var temporary = ListFile + "." + Guid.NewGuid().ToString("N") + ".tmp";
            using (var stream = new FileStream(temporary, FileMode.CreateNew))
            {
                Serializer().WriteObject(stream, list);
                stream.Flush(true);
            }
            if (File.Exists(ListFile)) File.Replace(temporary, ListFile, null); else File.Move(temporary, ListFile);
            accounts = list;
        }

        private static DataContractJsonSerializer Serializer() => new DataContractJsonSerializer(typeof(List<Account>));
    }
}
