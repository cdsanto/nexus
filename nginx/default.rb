# 1. Actualizar repositorios
apt_update 'Actualizar repositorios de Ubuntu' do
  action :update
end

# 2. Creación de Usuarios (El root ya existe por defecto en EC2)
user 'cicd' do
  comment 'Usuario para integracion continua con GitLab'
  home '/home/cicd'
  manage_home true
  shell '/bin/bash'
  action :create
end

user 'monitor' do
  comment 'Usuario para monitorear el server'
  home '/home/monitor'
  manage_home true
  shell '/bin/bash'
  action :create
end

# 3. Instalación de Nginx, MariaDB (Base de datos), PHP y herramientas
paquetes = %w(nginx mariadb-server php-fpm php-mysql wget tar)
paquetes.each do |pkg|
  package pkg do
    action :install
  end
end

# 4. Iniciar Servicios
service 'nginx' do
  action [:enable, :start]
end

service 'mariadb' do
  action [:enable, :start]
end

# 5. Crear la base de datos para WordPress
execute 'crear_base_datos_wp' do
  command 'mysql -e "CREATE DATABASE IF NOT EXISTS wordpress;"'
  not_if 'mysql -e "SHOW DATABASES;" | grep wordpress'
end

# 6. Descargar y preparar WordPress
remote_file '/tmp/latest.tar.gz' do
  source 'https://wordpress.org/latest.tar.gz'
  action :create
  not_if { ::File.exist?('/var/www/html/wordpress/index.php') }
end

execute 'extraer_wordpress' do
  command 'tar -xzf /tmp/latest.tar.gz -C /var/www/html/'
  not_if { ::File.exist?('/var/www/html/wordpress/index.php') }
end

# 7. Permisos para que Nginx pueda leer WordPress
directory '/var/www/html/wordpress' do
  owner 'www-data'
  group 'www-data'
  recursive true
  action :create
end
# 8. Configurar Nginx para que entienda PHP y cargue WordPress
file '/etc/nginx/sites-available/default' do
  content <<-EOF
server {
    listen 8080 default_server;
    listen [::]:8080 default_server;

    # Cambiamos la raíz directamente a la carpeta de WordPress
    root /var/www/html/wordpress;

    # Agregamos index.php para que Nginx lo busque primero
    index index.php index.html index.htm index.nginx-debian.html;

    server_name _;

    location / {
        try_files $uri $uri/ /index.php?$args;
    }

    # Bloque para pasar los scripts PHP a FastCGI server (PHP-FPM)
    location ~ \\.php$ {
        include snippets/fastcgi-php.conf;
        # Usa el socket de PHP 8.1 que instalamos
        fastcgi_pass unix:/run/php/php8.1-fpm.sock;
    }

    # Denegar acceso a archivos .htaccess
    location ~ /\\.ht {
        deny all;
    }
}
  EOF
  # Si este archivo cambia, reiniciamos Nginx para aplicar cambios
  notifies :restart, 'service[nginx]', :delayed
end