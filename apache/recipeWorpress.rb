# 1. Actualizar los paquetes del sistema
execute 'update-packages' do
  command 'dnf update -y'
end

# 1.5 Limpiar el archivo de repositorio fallido para evitar errores de conexión (404)
file '/etc/yum.repos.d/mariadb.repo' do
  action :delete
end

# 2. Instalar Apache, PHP y MariaDB 10.11 (Nativo de Amazon Linux 2023)
# Se consolidó en un solo bloque para mayor eficiencia.
package %w(httpd php php-mysqlnd php-gd mariadb1011-server) do
  action :install
  flush_cache [ :before ]
end

# 3. Asegurar que los servicios estén corriendo y habilitados
service 'httpd' do
  action [:enable, :start]
end

# En AL2023 el servicio se registra como 'mariadb' independientemente de la versión
service 'mariadb' do
  action [:enable, :start]
end

# 4. Descargar y extraer WordPress
remote_file '/tmp/wordpress.tar.gz' do
  source 'https://wordpress.org/latest.tar.gz'
  mode '0644'
end

execute 'extract-wordpress' do
  command 'tar -xzf /tmp/wordpress.tar.gz -C /var/www/html --strip-components=1'
  not_if { ::File.exist?('/var/www/html/wp-settings.php') }
end

# 5. Ajustar permisos para Apache
execute 'chown-apache' do
  command 'chown -R apache:apache /var/www/html'
end

# 6. Crear el archivo de configuración inicial
execute 'setup-config' do
  command 'cp /var/www/html/wp-config-sample.php /var/www/html/wp-config.php'
  not_if { ::File.exist?('/var/www/html/wp-config.php') }
end

# 7. Configurar la Base de Datos en MariaDB
# Se utiliza el nodo de atributos que definimos en attributes/default.rb
execute 'create-wordpress-db' do
  command <<-EOH
    mysql -u root -e "CREATE DATABASE IF NOT EXISTS #{node['wordpress']['db']['name']};"
    mysql -u root -e "CREATE USER IF NOT EXISTS '#{node['wordpress']['db']['user']}'@'localhost' IDENTIFIED BY '#{node['wordpress']['db']['password']}';"
    mysql -u root -e "GRANT ALL PRIVILEGES ON #{node['wordpress']['db']['name']}.* TO '#{node['wordpress']['db']['user']}'@'localhost';"
    mysql -u root -e "FLUSH PRIVILEGES;"
  EOH
  sensitive true
end

# 8. Inyectar los atributos en el archivo wp-config.php y reiniciar Apache
ruby_block 'configure-wp-config' do
  block do
    file_path = "/var/www/html/wp-config.php"
    content = File.read(file_path)
    content.gsub!(/database_name_here/, node['wordpress']['db']['name'])
    content.gsub!(/username_here/,      node['wordpress']['db']['user'])
    content.gsub!(/password_here/,      node['wordpress']['db']['password'])
    File.write(file_path, content)
  end
  only_if { ::File.exist?('/var/www/html/wp-config.php') }
  notifies :restart, 'service[httpd]', :immediately
end